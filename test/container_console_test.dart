import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dcompose/core/models/server_profile.dart';
import 'package:dcompose/core/ws/container_console.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'DPanel console: auth, output isolation, key/size frames and close',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final request = Completer<HttpRequest>();
      final frames = <dynamic>[];
      final closed = Completer<void>();
      const channel = '/console/container/abc123';
      const output = '\x1b[32m容器\x1b[0m\r\n# ';
      server.listen((req) async {
        request.complete(req);
        final socket = await WebSocketTransformer.upgrade(req);
        socket.add(jsonEncode({'type': 'event:fd', 'data': 'not output'}));
        socket.add(
          jsonEncode({'type': '$channel-other', 'data': 'wrong container'}),
        );
        socket.add(jsonEncode({'type': channel, 'data': output}));
        await for (final frame in socket) {
          frames.add(jsonDecode(frame as String));
        }
        closed.complete();
      });
      final console = ContainerConsole('abc123');
      addTearDown(console.close);
      final stream = await console.connect(
        ServerProfile(
          id: 'test',
          name: 'local',
          username: '',
          password: '',
          token: 'test-token',
          baseUrl: 'http://127.0.0.1:${server.port}/prefix/',
        ),
        shell: '/bin/ash',
        columns: 42,
        rows: 22,
      );
      final req = await request.future;
      expect(req.uri.path, '/prefix/dpanel/ws/common$channel');
      expect(req.uri.queryParameters, {
        'cmd': '/bin/ash',
        'width': '42',
        'height': '22',
      });
      expect(req.headers.value('X-DPanel-Authorization'), 'Bearer test-token');
      final outputReceived = Completer<String>();
      stream.listen(outputReceived.complete);
      expect(
        await outputReceived.future.timeout(const Duration(seconds: 3)),
        output,
      );
      console.input('你好\r');
      console.input('\x03');
      console.resize(85, 19);
      console.close();
      console.input('not sent');
      await closed.future.timeout(const Duration(seconds: 3));
      expect(frames, [
        {
          'type': channel,
          'content': {'command': '你好\r'},
        },
        {
          'type': channel,
          'content': {'command': '\x03'},
        },
        {
          'type': channel,
          'size': {'width': 85, 'height': 19},
        },
      ]);
    },
  );
}
