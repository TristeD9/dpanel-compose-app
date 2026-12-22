import 'package:dcompose/core/models/compose_models.dart';
import 'package:dcompose/core/models/container_models.dart';
import 'package:dcompose/core/models/image_models.dart';
import 'package:dcompose/core/models/server_profile.dart';
import 'package:dcompose/core/providers/app_providers.dart';
import 'package:dcompose/core/router/app_router.dart';
import 'package:dcompose/core/theme/app_theme.dart';
import 'package:dcompose/core/ws/dpanel_ws_service.dart';
import 'package:dcompose/features/compose/clipboard_sniffer.dart';
import 'package:dcompose/features/compose/compose_detail_page.dart';
import 'package:dcompose/features/compose/compose_list_tab.dart';
import 'package:dcompose/features/compose/compose_providers.dart';
import 'package:dcompose/features/container/container_detail_page.dart';
import 'package:dcompose/features/container/container_list_tab.dart';
import 'package:dcompose/features/container/container_log_page.dart';
import 'package:dcompose/features/container/container_providers.dart';
import 'package:dcompose/features/container/container_terminal_page.dart';
import 'package:dcompose/features/editor/compose_editor_page.dart';
import 'package:dcompose/features/editor/yaml_code_editor.dart';
import 'package:dcompose/features/editor/yaml_env_utils.dart';
import 'package:dcompose/features/image/image_detail_page.dart';
import 'package:dcompose/features/image/image_list_tab.dart';
import 'package:dcompose/features/image/image_providers.dart';
import 'package:dcompose/features/logs/compose_log_page.dart';
import 'package:dcompose/features/logs/deploy_progress_sheet.dart';
import 'package:dcompose/features/server/server_connect_page.dart';
import 'package:dcompose/features/server/server_settings_tab.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:re_editor/re_editor.dart';

class _FakeSessionNotifier extends ServerSessionNotifier {
  _FakeSessionNotifier(this._initial);
  final ServerSessionState _initial;

  @override
  ServerSessionState build() => _initial;
}

class _FakeComposeListNotifier extends ComposeListNotifier {
  _FakeComposeListNotifier(this._data);
  final ComposeListResponse _data;

  @override
  Future<ComposeListResponse> build() async => _data;
}

class _FakeImageListNotifier extends ImageListNotifier {
  _FakeImageListNotifier(this._items);
  final List<DockerImageItem> _items;

  @override
  Future<List<DockerImageItem>> build() async => _items;
}

class _FakeContainerListNotifier extends ContainerListNotifier {
  _FakeContainerListNotifier(this._items);
  final List<DockerContainerItem> _items;

  @override
  Future<List<DockerContainerItem>> build() async => _items;
}

class _FakeClipboardNotifier extends ClipboardBannerNotifier {
  _FakeClipboardNotifier(this._candidate);
  final ClipboardComposeCandidate? _candidate;

  @override
  ClipboardComposeCandidate? build() => _candidate;

  @override
  Future<void> checkClipboard({bool force = false}) async {}
}

class _FakeSettingsNotifier extends AppSettingsNotifier {
  @override
  AppSettingsState build() => const AppSettingsState();
}

class _FakeWsService extends DpanelWsService {
  @override
  Future<void> connect(ServerProfile profile) async {}

  @override
  Future<void> ensureConnected(ServerProfile? profile) async {}
}

void main() {
  const sampleServer = ServerProfile(
    id: 's1',
    name: '家里超长名称NAS服务器-192.168.1.100',
    baseUrl: 'https://dpanel.boombiu.cn',
    username: 'admin',
    password: 'secret',
    token: 'fake-token',
  );

  const sampleCompose = ComposeItem(
    id: 1,
    name: 'very-long-compose-project-name-for-stress-test',
    title: '这是一个很长的中文备注标题用来测试小屏会不会出现布局溢出',
    setting: ComposeSetting(
      status: 'running(3), exited(1)',
      type: 'storagePath',
      updatedAt: '2026-12-09 08:45:00',
      environment: [
        ComposeEnvItem(name: 'MYSQL_ROOT_PASSWORD', value: 'super_secret'),
        ComposeEnvItem(name: 'HTTP_PORT', value: '8080'),
      ],
    ),
  );

  const sampleContainer = ComposeContainerItem(
    name: '/very-long-container-name-web-1',
    project: 'very-long-compose-project-name-for-stress-test',
    service: 'web-frontend',
    state: 'running',
    status: 'Up 2 hours (healthy)',
    health: 'healthy',
    publishers: [
      ContainerPublisher(
        url: '0.0.0.0',
        targetPort: 80,
        publishedPort: 8080,
        protocol: 'tcp',
      ),
    ],
  );

  const sampleDetail = ComposeDetailResponse(
    detail: sampleCompose,
    yaml: 'services:\n  web:\n    image: nginx:alpine\n    ports:\n      - "\${HTTP_PORT:-8080}:80"\n',
    yamlOverride: '',
    containerList: [sampleContainer],
    serviceNames: ['web-frontend', 'redis-cache'],
    workingDir: '/dpanel/compose/very-long-compose-project-name-for-stress-test',
  );

  Future<void> pumpNarrowPage(
    WidgetTester tester,
    Widget child, {
    required List<dynamic> overrides,
    bool dark = false,
  }) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final errors = <FlutterErrorDetails>[];
    final prevHandler = FlutterError.onError;
    FlutterError.onError = (details) {
      errors.add(details);
    };
    addTearDown(() {
      FlutterError.onError = prevHandler;
    });

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: overrides.cast(),
        child: MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          builder: (context, widget) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(1.3),
            ),
            child: widget!,
          ),
          home: child,
        ),
      ),
    );
    await tester.pumpAndSettle();
    FlutterError.onError = prevHandler;

    final overflowErrors = errors
        .where((e) => e.exceptionAsString().contains('overflowed'))
        .toList();
    expect(
      overflowErrors,
      isEmpty,
      reason: overflowErrors.map((e) => e.exceptionAsString()).join('\n'),
    );
  }

  final baseSession = ServerSessionState(
    initialized: true,
    servers: const [sampleServer],
    activeServerId: sampleServer.id,
    envs: const [
      DockerEnvInfo(name: 'local', title: '本地 Docker 宿主机环境'),
    ],
    currentEnvName: 'local',
    currentEnvTitle: '本地 Docker 宿主机环境',
  );

  testWidgets('ServerConnectPage has zero overflow at 320px + 1.3x scale',
      (tester) async {
    await pumpNarrowPage(
      tester,
      const ServerConnectPage(),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
        wsServiceProvider.overrideWithValue(_FakeWsService()),
      ],
    );
  });

  testWidgets('ComposeListTab (all 4 states + scroll FAB) has zero overflow at 320px + 1.3x scale',
      (tester) async {
    const stoppedCompose = ComposeItem(
      id: 2,
      name: 'stopped-redis-cache',
      title: '已停止的缓存服务',
      setting: ComposeSetting(status: 'exited(1)', type: 'text'),
    );
    const waitingCompose = ComposeItem(
      id: 3,
      name: 'draft-postgres',
      title: '未部署草稿',
      setting: ComposeSetting(status: 'waiting', type: 'text'),
    );
    const errorCompose = ComposeItem(
      id: 4,
      name: 'broken-app',
      title: '异常测试项',
      setting: ComposeSetting(status: 'error', type: 'text'),
    );

    await pumpNarrowPage(
      tester,
      const ComposeListTab(),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
        composeListProvider.overrideWith(
          () => _FakeComposeListNotifier(
            const ComposeListResponse(
              list: [
                sampleCompose,
                stoppedCompose,
                waitingCompose,
                errorCompose,
              ],
              containerList: [sampleContainer],
            ),
          ),
        ),
        clipboardBannerProvider.overrideWith(
          () => _FakeClipboardNotifier(
            const ClipboardComposeCandidate(
              kind: ClipboardComposeKind.yaml,
              rawContent: 'services:\n  web:\n    image: nginx',
              suggestedName: 'web',
              services: ['web', 'redis', 'mysql', 'worker'],
            ),
          ),
        ),
      ],
    );

    // Top-right '+' button and new reference-style card pills / bottom 4-button row
    expect(find.byTooltip('新建 Compose'), findsOneWidget);
    expect(find.text('销毁'), findsWidgets);
    expect(find.text('面板托管'), findsWidgets);
    // Single-env server should hide the top env pill automatically.
    expect(find.text('本地 Docker 宿主机环境'), findsNothing);

    // Open top-left frosted-glass server switcher modal and verify zero overflow.
    await tester.tap(find.text(baseSession.activeServer!.name));
    await tester.pumpAndSettle();
    expect(find.text('切换 DPanel 服务器'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();

    // Tap top-right '+' button to verify frosted glass create menu has zero overflow at 320px + 1.3x.
    await tester.tap(find.byTooltip('新建 Compose'));
    await tester.pumpAndSettle();
    expect(find.text('从剪贴板导入'), findsOneWidget);
    expect(find.text('空白编辑器'), findsOneWidget);
    expect(find.text('URL / Git 导入'), findsOneWidget);
  });

  testWidgets('ComposeDetailPage has zero overflow at 320px + 1.3x scale',
      (tester) async {
    await pumpNarrowPage(
      tester,
      const ComposeDetailPage(apiId: '1'),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
        composeDetailProvider('1').overrideWith((ref) async => sampleDetail),
      ],
    );
  });

  testWidgets('ComposeEditorPage (YAML + .env) has zero overflow at 320px + 1.3x scale',
      (tester) async {
    await pumpNarrowPage(
      tester,
      const ComposeEditorPage(editDetail: sampleDetail),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
        wsServiceProvider.overrideWithValue(_FakeWsService()),
      ],
    );
    await tester.tap(find.textContaining('.env'));
    await tester.pumpAndSettle();
  });

  testWidgets('ServerSettingsTab has zero overflow at 320px + 1.3x scale',
      (tester) async {
    await pumpNarrowPage(
      tester,
      const ServerSettingsTab(),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
        wsServiceProvider.overrideWithValue(_FakeWsService()),
      ],
    );
  });

  testWidgets('DeployOptionsCard and ProgressCard have zero overflow at 320px + 1.3x scale',
      (tester) async {
    await pumpNarrowPage(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: Column(
            children: [
              ElevatedButton(
                onPressed: () => showDeployOptionsSheet(
                  context,
                  availableServices: const ['web-frontend', 'redis-cache', 'postgres-db'],
                ),
                child: const Text('open_deploy_opts'),
              ),
              ElevatedButton(
                onPressed: () => showComposeProgressSheet(
                  context,
                  composeApiId: '1',
                  title: '停止容器 · very-long-compose-project-name',
                  requireWs: false,
                  task: (log) async {
                    log('正在通过 Docker SDK 停止容器 web ...');
                  },
                ),
                child: const Text('open_progress'),
              ),
            ],
          ),
        ),
      ),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
        wsServiceProvider.overrideWithValue(_FakeWsService()),
      ],
    );

    await tester.tap(find.text('open_deploy_opts'));
    await tester.pumpAndSettle();
    expect(find.text('部署选项'), findsOneWidget);
    expect(const DeployOptions().createPath, isFalse);
    expect(find.text('面板拉取'), findsOneWidget);
    expect(find.text('命令拉取'), findsOneWidget);
    await tester.tap(find.text('面板拉取'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('开始部署'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始部署'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open_progress'));
    await tester.pumpAndSettle();
    expect(find.text('完成'), findsOneWidget);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
  });

  testWidgets('LiquidGlassTabBar renders and switches cleanly at 320px + 1.3x scale',
      (tester) async {
    int selected = 0;
    await pumpNarrowPage(
      tester,
      StatefulBuilder(
        builder: (context, setState) => Scaffold(
          body: Stack(
            children: [
              const Positioned.fill(child: ColoredBox(color: Color(0xFFFF7A30))),
              Positioned(
                left: 0,
                right: 0,
                bottom: 12,
                child: Center(
                  child: LiquidGlassTabBar(
                    selectedIndex: selected,
                    onSelected: (i) => setState(() => selected = i),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      overrides: const [],
    );

    expect(find.text('Compose'), findsOneWidget);
    expect(find.text('容器'), findsOneWidget);
    expect(find.text('镜像'), findsOneWidget);
    expect(find.text('服务器'), findsOneWidget);
    await tester.tap(find.text('容器'));
    await tester.pumpAndSettle();
    expect(selected, 1);
    await tester.tap(find.text('镜像'));
    await tester.pumpAndSettle();
    expect(selected, 2);
    await tester.tap(find.text('服务器'));
    await tester.pumpAndSettle();
    expect(selected, 3);
  });

  testWidgets('ComposeLogPage has zero overflow at 320px + 1.3x scale',
      (tester) async {
    await pumpNarrowPage(
      tester,
      const ComposeLogPage(apiId: '1'),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
        activeApiClientProvider.overrideWithValue(null),
      ],
    );
  });

  testWidgets(
      'DestroyConfirmDialog enforces selection, links deletePath with alert, and has zero overflow at 320px + 1.3x scale',
      (tester) async {
    Map<String, bool>? result;
    await pumpNarrowPage(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () async {
              result = await showDestroyConfirmDialog(
                context,
                item: sampleDetail.detail,
                containerCount: 2,
              );
            },
            child: const Text('open_destroy'),
          ),
        ),
      ),
      overrides: const [],
    );

    await tester.tap(find.text('open_destroy'));
    await tester.pumpAndSettle();

    // Initially nothing checked -> confirm button disabled.
    final confirmFinder = find.widgetWithText(FilledButton, '确认销毁');
    expect(confirmFinder, findsOneWidget);
    expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

    // Check '删除此容器' -> confirm button enabled.
    await tester.tap(find.text('删除此容器'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNotNull);

    // Uncheck '删除此容器' -> confirm button disabled again.
    await tester.tap(find.text('删除此容器'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(confirmFinder).onPressed, isNull);

    // Check '删除 Compose 任务记录' -> auto-links directory and pops explanation dialog.
    final deleteTaskFinder = find.text('删除 Compose 任务记录');
    await tester.ensureVisible(deleteTaskFinder);
    await tester.pumpAndSettle();
    await tester.tap(deleteTaskFinder);
    await tester.pumpAndSettle();

    expect(find.text('已联动勾选「同时删除宿主机配置目录」'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    // Confirm destroy and verify all linked flags.
    await tester.tap(confirmFinder);
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!['deleteContainer'], isTrue);
    expect(result!['deleteData'], isTrue);
    expect(result!['deletePath'], isTrue);
  });

  testWidgets(
      'YamlCodeEditor select-all opens floating menu, switches bottom bar, deletes and undoes cleanly at 320px + 1.3x scale',
      (tester) async {
    const initialYaml = 'services:\n  web:\n    image: nginx:alpine\n';
    final controller = CodeLineEditingController.fromText(initialYaml);
    addTearDown(controller.dispose);

    await pumpNarrowPage(
      tester,
      Scaffold(
        body: YamlCodeEditor(
          controller: controller,
          fontSize: 13.5,
        ),
      ),
      overrides: const [],
    );

    // Tap bottom '全选' -> selects all, switches bottom bar to selection mode, shows floating menu.
    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();

    expect(controller.selection.isCollapsed, isFalse);
    expect(controller.selectedText, initialYaml);
    expect(find.text('替换粘贴'), findsOneWidget);
    expect(find.text('取消选择'), findsOneWidget);
    expect(find.text('删除'), findsNWidgets(2)); // floating menu + bottom selection bar

    // Tap '删除' on floating menu -> empties YAML and exits selection mode.
    await tester.tap(find.text('删除').first);
    await tester.pumpAndSettle();

    expect(controller.text, isEmpty);
    expect(find.text('全选'), findsOneWidget);
    expect(find.text('已删除选中内容'), findsOneWidget);

    // Tap SnackBar '撤销' -> restores full YAML content.
    await tester.tap(find.widgetWithText(SnackBarAction, '撤销'));
    await tester.pumpAndSettle();

    expect(controller.text, initialYaml);
  });

  testWidgets(
      'ImageListTab, PullImageSheet, and ImageDetailPage have zero overflow at 320px + 1.3x scale',
      (tester) async {
    final sampleImages = [
      const DockerImageItem(
        id: 'sha256:111122223333444455556666777788889999aaaabbbbccccddddeeeeffff0000',
        repoTags: ['nginx:alpine', 'myrepo/nginx:prod'],
        size: 48200000,
        created: 1765000000,
        containers: 2,
        labels: {'com.dpanel.image.arch': 'amd64'},
      ),
      const DockerImageItem(
        id: 'sha256:abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789',
        repoTags: ['ghcr.io/very-long-org/unused-app-service:v2.3.4'],
        size: 312000000,
        created: 1764000000,
        containers: 0,
        labels: {'com.dpanel.image.arch': 'arm64'},
      ),
    ];

    await pumpNarrowPage(
      tester,
      const ImageListTab(),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        imageListProvider.overrideWith(() => _FakeImageListNotifier(sampleImages)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
      ],
    );

    expect(find.text('镜像'), findsOneWidget);
    expect(find.text('nginx'), findsOneWidget);
    expect(find.byTooltip('拉取镜像'), findsOneWidget);

    // Open PullImageSheet via top-right '+' button
    await tester.tap(find.byTooltip('拉取镜像'));
    await tester.pumpAndSettle();
    expect(find.text('拉取镜像'), findsOneWidget);
    expect(find.text('搜索'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded).first);
    await tester.pumpAndSettle();
  });

  testWidgets('ImageDetailPage has zero overflow at 320px + 1.3x scale',
      (tester) async {
    const sampleImg = DockerImageItem(
      id: 'sha256:111122223333444455556666777788889999aaaabbbbccccddddeeeeffff0000',
      repoTags: ['nginx:alpine', 'myrepo/nginx:prod'],
      size: 48200000,
      created: 1765000000,
      containers: 2,
      labels: {'com.dpanel.image.arch': 'amd64'},
    );
    const sampleImgDetail = DockerImageDetail(
      id: 'sha256:111122223333444455556666777788889999aaaabbbbccccddddeeeeffff0000',
      repoTags: ['nginx:alpine', 'myrepo/nginx:prod'],
      architecture: 'amd64',
      os: 'linux',
      size: 48200000,
      created: '2026-12-09T10:00:00Z',
      exposedPorts: ['80/tcp', '443/tcp'],
      volumes: ['/var/cache/nginx'],
      env: ['NGINX_VERSION=1.27.3', 'TZ=Asia/Shanghai'],
      cmd: ['nginx', '-g', 'daemon off;'],
      workingDir: '/etc/nginx',
    );
    final generatedYaml = sampleImgDetail.generateStarterComposeYaml();
    expect(validateComposeYaml(generatedYaml).isValid, isTrue);
    expect(generatedYaml, contains('image: nginx:alpine'));
    expect(generatedYaml, contains('"80:80"'));

    await pumpNarrowPage(
      tester,
      ImageDetailPage(
        imageId: sampleImgDetail.id,
        summary: sampleImg,
      ),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        imageDetailProvider(sampleImgDetail.id)
            .overrideWith((ref) async => sampleImgDetail),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
      ],
    );

    expect(find.text('建 Compose'), findsOneWidget);
    expect(find.text('拉取更新'), findsOneWidget);
  });

  testWidgets(
      'ContainerListTab (Style-A 2-column grid) has zero overflow at 320px + 1.3x scale',
      (tester) async {
    const sampleContainers = [
      DockerContainerItem(
        id: '9f3d8a71e4c200001111222233334444',
        names: ['/aaa-redis-stopped'],
        image: 'redis:7-alpine',
        state: 'exited',
        status: 'Exited (0) 2 hours ago',
        ports: [ContainerPortBinding(publicPort: 6379, privatePort: 6379)],
      ),
      DockerContainerItem(
        id: 'b8c9d0e1f2a300001111222233334444',
        names: ['/dpanel'],
        image: 'dpanel/dpanel:latest',
        state: 'running',
        status: 'Up 6 days (healthy)',
        ports: [ContainerPortBinding(publicPort: 8807, privatePort: 8080)],
        labels: {'com.dpanel.container.dpanel-self': 'true'},
      ),
      DockerContainerItem(
        id: '7c2e19a4f08b00001111222233334444',
        names: ['/alist-nas'],
        image: 'xhofe/alist:latest',
        state: 'paused',
        status: 'Up 2 days (Paused)',
      ),
      DockerContainerItem(
        id: '4a1f9c22b0e100001111222233334444',
        names: ['/nginx-proxy-very-long-name'],
        image: 'nginx:alpine',
        state: 'running',
        status: 'Up 3 days',
        ports: [
          ContainerPortBinding(publicPort: 80, privatePort: 80),
          ContainerPortBinding(publicPort: 443, privatePort: 443),
        ],
        labels: {'com.docker.compose.project': 'web'},
      ),
    ];

    await pumpNarrowPage(
      tester,
      const ContainerListTab(),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        containerListProvider
            .overrideWith(() => _FakeContainerListNotifier(sampleContainers)),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
      ],
    );

    expect(find.text('容器'), findsOneWidget);
    // Standalone top summary strip removed; counts live directly in filter pills.
    expect(find.text('总容器'), findsNothing);
    expect(find.text('全部 4'), findsOneWidget);
    expect(find.text('运行中 2'), findsOneWidget);
    expect(find.text('已停止 2'), findsOneWidget);
    expect(find.text('dpanel'), findsOneWidget);
    expect(find.text('面板自身'), findsOneWidget);
    expect(find.text('aaa-redis-stopped'), findsOneWidget);

    // Running containers must appear above paused and stopped containers.
    final runningY = tester.getTopLeft(find.text('dpanel')).dy;
    final pausedY = tester.getTopLeft(find.text('alist-nas')).dy;
    final stoppedY = tester.getTopLeft(find.text('aaa-redis-stopped')).dy;
    expect(runningY, lessThan(stoppedY));
    expect(pausedY, lessThanOrEqualTo(stoppedY));
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('打开终端'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.more_vert_rounded).last);
    await tester.pumpAndSettle();
    expect(find.text('打开终端'), findsNothing);
  });

  testWidgets(
      'ContainerDetailPage and ContainerLogPage have zero overflow at 320px + 1.3x scale',
      (tester) async {
    const detail = DockerContainerDetail(
      id: '4a1f9c22b0e18d7a3e6b21f084c912d8a4b0',
      name: '/nginx-proxy',
      image: 'nginx:alpine',
      state: 'running',
      running: true,
      restartPolicy: 'unless-stopped',
      ports: [
        ContainerPortBinding(publicPort: 80, privatePort: 80),
        ContainerPortBinding(publicPort: 443, privatePort: 443),
      ],
      networks: [
        ContainerNetworkInfo(name: 'dpanel-local', ipAddress: '172.18.0.5'),
      ],
      mounts: [
        ContainerMountInfo(
          source: '/data/nginx/conf',
          destination: '/etc/nginx/conf.d',
          rw: false,
        ),
        ContainerMountInfo(
          source: '/data/nginx/html',
          destination: '/usr/share/nginx/html',
          rw: true,
        ),
      ],
      env: ['TZ=Asia/Shanghai', 'DB_PASSWORD=supersecret'],
      labels: {'com.docker.compose.project': 'web'},
    );

    await pumpNarrowPage(
      tester,
      const ContainerDetailPage(
        containerId: '4a1f9c22b0e18d7a3e6b21f084c912d8a4b0',
      ),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        containerDetailProvider(detail.id).overrideWith((ref) async => detail),
        activeApiClientProvider.overrideWithValue(null),
        wsServiceProvider.overrideWithValue(_FakeWsService()),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
      ],
    );

    expect(find.text('实时资源监控'), findsOneWidget);
    final terminalButton = find.widgetWithIcon(IconButton, Icons.terminal_rounded);
    expect(tester.widget<IconButton>(terminalButton).onPressed, isNotNull);
    expect(find.text('Compose · web ▸'), findsNothing);
    final parsedStats = ContainerLiveStats.parseFromWsData({
      'cpu': 12.5,
      'memory': {'in': 104857600, 'out': 1073741824},
      'networkTotal': {'in': 2048, 'out': 4096},
      'blockTotal': {'in': 8192, 'out': 16384},
    });
    expect(parsedStats, isNotNull);
    expect(parsedStats!.cpuPercent, closeTo(12.5, 0.01));
    expect(parsedStats.netRxBytes, 4096);
    expect(parsedStats.netTxBytes, 2048);
    expect(parsedStats.blockReadBytes, 16384);
    expect(parsedStats.blockWriteBytes, 8192);
    await tester.scrollUntilVisible(
      find.text('••••••••'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('••••••••'), findsOneWidget);
  });

  testWidgets('Terminal stays readable when disconnected on a narrow screen', (tester) async {
    await pumpNarrowPage(tester,
      const ContainerTerminalPage(containerId: 'abc123', containerName: 'very-long-container-name'),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        activeApiClientProvider.overrideWithValue(null),
      ],
    );
    expect(find.text('重连'), findsOneWidget);
    expect(find.text('粘贴'), findsNothing);
    await tester.tap(find.byTooltip('终端选项'));
    await tester.pumpAndSettle();
    expect(find.text('新建会话 · /bin/bash'), findsOneWidget);
  });

  for (final dark in [false, true]) {
    for (final (page, title) in const [
      (ContainerLogPage(containerId: 'abc123', containerName: 'nginx'), '容器日志 · nginx'),
      (ComposeLogPage(apiId: '1'), '实时容器日志'),
    ]) {
      testWidgets('$title contrast on dark header (dark mode: $dark)', (tester) async {
        await pumpNarrowPage(tester, page, dark: dark, overrides: [
          serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
          activeApiClientProvider.overrideWithValue(null),
          wsServiceProvider.overrideWithValue(_FakeWsService()),
        ]);
        final header = tester.widget<AppBar>(find.byType(AppBar));
        final text = tester.widget<RichText>(find.descendant(of: find.text(title), matching: find.byType(RichText)));
        final fg = text.text.style!.color!.computeLuminance();
        final bg = header.backgroundColor!.computeLuminance();
        expect((fg + 0.05) / (bg + 0.05), greaterThan(7));
      });
    }
  }

  testWidgets('ContainerLogPage has zero overflow at 320px + 1.3x scale',
      (tester) async {
    await pumpNarrowPage(
      tester,
      const ContainerLogPage(
        containerId: '4a1f9c22b0e1',
        containerName: 'nginx-proxy',
      ),
      overrides: [
        serverSessionProvider.overrideWith(() => _FakeSessionNotifier(baseSession)),
        activeApiClientProvider.overrideWithValue(null),
        wsServiceProvider.overrideWithValue(_FakeWsService()),
        appSettingsProvider.overrideWith(_FakeSettingsNotifier.new),
      ],
    );
  });
}
