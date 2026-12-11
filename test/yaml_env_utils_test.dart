import 'package:dcompose/core/models/compose_models.dart';
import 'package:dcompose/core/models/container_models.dart';
import 'package:dcompose/core/models/image_models.dart';
import 'package:dcompose/core/network/api_exception.dart';
import 'package:dcompose/features/editor/yaml_env_utils.dart';
import 'package:dcompose/features/compose/clipboard_sniffer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('validateComposeYaml', () {
    test('accepts valid compose yaml and lists services', () {
      const yaml = '''
services:
  web:
    image: nginx:alpine
  redis:
    image: redis:7-alpine
''';
      final result = validateComposeYaml(yaml);
      expect(result.isValid, isTrue);
      expect(result.services, ['web', 'redis']);
    });

    test('rejects yaml without top-level services', () {
      final result = validateComposeYaml('version: "3"\nnetworks:\n  net1: {}\n');
      expect(result.isValid, isFalse);
      expect(result.errorMessage, contains('services'));
    });

    test('reports line number on syntax error', () {
      const badYaml = 'services:\n  web:\n    ports:\n     - "80:80"\n    image: [broken\n';
      final result = validateComposeYaml(badYaml);
      expect(result.isValid, isFalse);
      expect(result.errorLine, isNotNull);
    });
  });

  group('env extraction and dotenv conversion', () {
    test('extracts variables with defaults without overwriting existing ones', () {
      const yaml = '''
services:
  app:
    ports:
      - "\${HTTP_PORT:-8080}:80"
    environment:
      API_KEY: \${API_KEY}
      DB_PASS: \${DB_PASS:?missing}
''';
      final existing = [
        const ComposeEnvItem(name: 'HTTP_PORT', value: '9000'),
      ];
      final merged = extractEnvVarsFromYaml(yaml, existing);
      final map = {for (final e in merged) e.name: e.value};
      expect(map['HTTP_PORT'], '9000');
      expect(map['API_KEY'], '');
      expect(map['DB_PASS'], '');
    });

    test('round-trips dotenv text with quotes and comments', () {
      const raw = '''
# comment line
export APP_PORT=8080
APP_NAME="My Compose App"
EMPTY_VAL=
''';
      final parsed = parseDotEnvText(raw, const []);
      expect(parsed.length, 3);
      expect(parsed[0].name, 'APP_PORT');
      expect(parsed[0].value, '8080');
      expect(parsed[1].name, 'APP_NAME');
      expect(parsed[1].value, 'My Compose App');

      final serialized = envItemsToDotEnvText(parsed);
      expect(serialized, contains('APP_PORT=8080'));
      expect(serialized, contains('APP_NAME="My Compose App"'));
    });
  });

  group('ClipboardSniffer', () {
    test('detects compose yaml and sanitizes suggested name', () {
      const raw = '''
name: My_App 01
services:
  web:
    image: nginx
''';
      final candidate = ClipboardSniffer.inspect(raw);
      expect(candidate, isNotNull);
      expect(candidate!.kind, ClipboardComposeKind.yaml);
      expect(candidate.suggestedName, 'my_app-01');
      expect(candidate.services, ['web']);
    });

    test('detects raw compose yaml url and github git url', () {
      final rawUrl = ClipboardSniffer.inspect(
        'https://raw.githubusercontent.com/user/alist/main/docker-compose.yml',
      );
      expect(rawUrl?.kind, ClipboardComposeKind.remoteUrl);

      final gitUrl = ClipboardSniffer.inspect(
        'https://github.com/donknap/dpanel.git',
      );
      expect(gitUrl?.kind, ClipboardComposeKind.gitUrl);
      expect(gitUrl?.suggestedName, 'dpanel');
    });

    test('ignores ordinary text', () {
      expect(ClipboardSniffer.inspect('hello world'), isNull);
    });
  });

  group('DpanelApiException', () {
    test('parses DPanel nested JSON error message and detects 2FA', () {
      final ex = DpanelApiException.fromRawMessage(
        '{"title":".userTwoFaEmpty","message":"[]","type":"error"}',
        statusCode: 500,
      );
      expect(ex.requiresTwoFa, isTrue);
      expect(ex.message, contains('2FA'));
    });

    test('detects HTML NoRoute fallback as routeNotFound', () {
      final ex = DpanelApiException.fromRawMessage(
        'not found',
        statusCode: 404,
      );
      expect(ex.isRouteNotFound, isTrue);
    });

    test('translates closed pipe error into helpful message', () {
      final ex = DpanelApiException.fromRawMessage(
        'io: read/write on closed pipe',
        statusCode: 500,
      );
      expect(ex.message, contains('执行管道被中断'));
    });
  });

  group('ImagePullLayerProgress and extractComposeImages', () {
    test('filters out empty and non-hex tag ghost layers at 0%', () {
      final layers = ImagePullLayerProgress.parseFromWsData({
        '': {'downloading': 0, 'extracting': 0},
        's6': {'downloading': 0, 'extracting': 0},
        '12d5c5eabb7d': {'downloading': 100, 'extracting': 100},
        '2e7b468813dc': {'downloading': 80, 'extracting': 0},
      });
      expect(layers.map((e) => e.layerId).toList(), [
        '12d5c5eabb7d',
        '2e7b468813dc',
      ]);
    });

    test('extractComposeImages resolves env vars and respects service filter', () {
      const yaml = '''
services:
  app:
    image: filebrowser/filebrowser:\${FB_TAG:-s6}
  db:
    image: postgres:\${PG_VER}
''';
      final all = extractComposeImages(
        yaml,
        envItems: const [ComposeEnvItem(name: 'PG_VER', value: '16-alpine')],
      );
      expect(all, ['filebrowser/filebrowser:s6', 'postgres:16-alpine']);

      final onlyApp = extractComposeImages(
        yaml,
        onlyServices: const ['app'],
      );
      expect(onlyApp, ['filebrowser/filebrowser:s6']);
    });

    test('ContainerLiveStats parses DPanel stats payload cleanly', () {
      // In DPanel Go stats.Usage: NetworkTotal/BlockTotal In = Tx/Write, Out = Rx/Read
      final stats = ContainerLiveStats.parseFromWsData({
        'cpu': 3.45,
        'memory': {'in': 52428800, 'out': 2147483648},
        'networkTotal': {'in': 524288, 'out': 1048576},
        'blockTotal': {'in': 1048576, 'out': 2097152},
      });
      expect(stats, isNotNull);
      expect(stats!.cpuPercent, closeTo(3.45, 0.01));
      expect(stats.formattedMemUsed, '50.0 MB');
      expect(stats.formattedMemLimit, '2.0 GB');
      expect(stats.formattedNetRx, '1.0 MB');
      expect(stats.formattedNetTx, '512 KB');
      expect(stats.formattedBlockRead, '2.0 MB');
      expect(stats.formattedBlockWrite, '1.0 MB');
    });
  });
}
