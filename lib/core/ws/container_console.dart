import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/server_profile.dart';

/// One shell, one socket. Never reconnect automatically or replay keystrokes.
class ContainerConsole {
  ContainerConsole(this.containerId);

  final String containerId;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  WebSocket? _socket;
  bool _closed = false;

  String get _channel => '/console/container/$containerId';

  Future<Stream<String>> connect(
    ServerProfile profile, {
    required String shell,
    required int columns,
    required int rows,
  }) async {
    final token = profile.token;
    if (_closed || _socket != null || token == null || token.isEmpty) {
      throw StateError('Invalid terminal session');
    }
    final base = Uri.parse(profile.normalizedBaseUrl);
    final uri = base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      pathSegments: [
        ...base.pathSegments,
        'dpanel',
        'ws',
        'common',
        'console',
        'container',
        containerId,
      ],
      queryParameters: {'cmd': shell, 'width': '$columns', 'height': '$rows'},
    );
    if (profile.allowSelfSignedCert) {
      _client.badCertificateCallback = (_, host, _) => host == base.host;
    }
    final socket =
        await WebSocket.connect(
          uri.toString(),
          customClient: _client,
          headers: {
            'X-DPanel-Authorization': 'Bearer $token',
            'Authorization': 'Bearer $token',
          },
        ).timeout(
          const Duration(seconds: 12),
          onTimeout: () {
            close();
            throw TimeoutException('Terminal handshake');
          },
        );
    if (_closed) {
      await socket.close();
      return const Stream.empty();
    }
    _socket = socket..pingInterval = const Duration(seconds: 15);
    return socket
        .where((frame) => frame is String)
        .map((frame) {
          final message = jsonDecode(frame as String);
          if (message is Map &&
              message['type'] == _channel &&
              message['data'] is String) {
            return message['data'] as String;
          }
          return '';
        })
        .where((text) => text.isNotEmpty);
  }

  void input(String text) => _send({
    'content': {'command': text},
  });

  void resize(int columns, int rows) => _send({
    'size': {'width': columns, 'height': rows},
  });

  void _send(Map<String, Object> payload) {
    final socket = _socket;
    if (!_closed && socket?.readyState == WebSocket.open) {
      socket!.add(jsonEncode({'type': _channel, ...payload}));
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _socket?.close();
    _client.close(force: true);
  }
}
