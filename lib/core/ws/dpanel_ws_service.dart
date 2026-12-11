import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/server_profile.dart';

class WsMessage {
  const WsMessage({
    required this.fd,
    required this.type,
    required this.data,
    this.respAt,
  });

  final String fd;
  final String type;
  final dynamic data;
  final DateTime? respAt;

  String get dataText {
    if (data == null) return '';
    if (data is String) return data as String;
    return jsonEncode(data);
  }

  factory WsMessage.fromJson(Map<String, dynamic> json) {
    return WsMessage(
      fd: json['fd']?.toString() ?? '',
      type: json['type']?.toString() ?? '',
      data: json['data'],
      respAt: json['respAt'] != null
          ? DateTime.tryParse(json['respAt'].toString())
          : null,
    );
  }
}

enum WsConnectionState { disconnected, connecting, connected }

class DpanelWsService {
  final _messageController = StreamController<WsMessage>.broadcast();
  final _stateController = StreamController<WsConnectionState>.broadcast();

  Stream<WsMessage> get messages => _messageController.stream;
  Stream<WsConnectionState> get connectionStates => _stateController.stream;

  WsConnectionState _state = WsConnectionState.disconnected;
  WsConnectionState get state => _state;

  String? _fd;
  String? get currentFd => _fd;
  Completer<String?>? _fdCompleter;

  ServerProfile? _activeProfile;
  WebSocket? _socket;
  StreamSubscription<dynamic>? _sub;
  Timer? _heartbeatTimer;
  Timer? _reconnectTimer;
  int _retryCount = 0;
  bool _manualDisconnect = false;

  Future<void> connect(ServerProfile profile) async {
    // Avoid closing an already-healthy socket for the same server & token,
    // because DPanel's ws.Collection.Leave cancels in-flight Compose progress pipes.
    if (_state == WsConnectionState.connected &&
        _socket != null &&
        _socket!.readyState == WebSocket.open &&
        _activeProfile?.normalizedBaseUrl == profile.normalizedBaseUrl &&
        _activeProfile?.token == profile.token) {
      _activeProfile = profile;
      return;
    }
    _activeProfile = profile;
    _manualDisconnect = false;
    _retryCount = 0;
    await _closeSocketOnly();
    await _openConnection();
  }

  /// Ensures a healthy WS connection before starting Compose operations so
  /// auto-reconnect does not interrupt DPanel's progress pipe mid-command.
  Future<void> ensureConnected(ServerProfile? profile) async {
    if (profile == null || (profile.token?.isEmpty ?? true)) return;
    if (_state == WsConnectionState.connected &&
        _socket != null &&
        _socket!.readyState == WebSocket.open) {
      return;
    }
    await connect(profile);
  }

  /// Ensures the WebSocket is connected AND waits until DPanel has delivered
  /// the `event:fd` handshake message so `AuthorizationFd` is populated.
  Future<String?> ensureConnectedWithFd(
    ServerProfile? profile, {
    Duration timeout = const Duration(seconds: 4),
  }) async {
    if (profile == null || (profile.token?.isEmpty ?? true)) return null;
    if (_fd != null &&
        _fd!.isNotEmpty &&
        _state == WsConnectionState.connected &&
        _socket != null &&
        _socket!.readyState == WebSocket.open) {
      return _fd;
    }

    // If socket claims to be open but still has no fd, wait briefly then force
    // a clean reconnect so DPanel immediately re-emits `event:fd`.
    if (_state == WsConnectionState.connected &&
        _socket != null &&
        _socket!.readyState == WebSocket.open &&
        (_fd == null || _fd!.isEmpty)) {
      final existingWait = _fdCompleter;
      if (existingWait != null && !existingWait.isCompleted) {
        final fd = await existingWait.future.timeout(
          const Duration(milliseconds: 1200),
          onTimeout: () => _fd,
        );
        if (fd != null && fd.isNotEmpty) return fd;
      }
      await _closeSocketOnly();
    }

    await connect(profile);
    if (_fd != null && _fd!.isNotEmpty) return _fd;

    final completer = _fdCompleter;
    if (completer == null) return _fd;
    try {
      return await completer.future.timeout(timeout, onTimeout: () => _fd);
    } catch (_) {
      return _fd;
    }
  }

  Future<void> disconnect() async {
    _manualDisconnect = true;
    _activeProfile = null;
    _fd = null;
    _completeFdWaiter(null);
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _closeSocketOnly();
    _setState(WsConnectionState.disconnected);
  }

  Stream<WsMessage> streamForType(String messageType) {
    return messages.where((m) => m.type == messageType);
  }

  void closeProgress(String messageType) {
    final socket = _socket;
    if (socket == null || socket.readyState != WebSocket.open) return;
    try {
      socket.add(
        jsonEncode({
          'type': 'progress:close',
          'data': messageType,
        }),
      );
    } catch (_) {}
  }

  Future<void> _openConnection() async {
    final profile = _activeProfile;
    final token = profile?.token;
    if (profile == null || token == null || token.isEmpty) {
      _setState(WsConnectionState.disconnected);
      return;
    }

    _setState(WsConnectionState.connecting);
    _fd = null;
    _completeFdWaiter(null);
    _fdCompleter = Completer<String?>();

    try {
      final base = Uri.parse(profile.normalizedBaseUrl);
      final wsScheme = base.scheme == 'https' ? 'wss' : 'ws';
      final cleanBasePath = base.path.endsWith('/')
          ? base.path.substring(0, base.path.length - 1)
          : base.path;
      final wsUri = Uri(
        scheme: wsScheme,
        host: base.host,
        port: base.hasPort ? base.port : null,
        path: '$cleanBasePath/dpanel/ws/common/notice',
        queryParameters: {'token': token},
      );

      final httpClient = HttpClient()
        ..connectionTimeout = const Duration(seconds: 10);
      if (profile.allowSelfSignedCert) {
        httpClient.badCertificateCallback = (_, _, _) => true;
      }

      final socket = await WebSocket.connect(
        wsUri.toString(),
        headers: {
          'X-DPanel-Authorization': 'Bearer $token',
          'Authorization': 'Bearer $token',
        },
        customClient: httpClient,
      );
      // Native RFC 6455 ping frames keep 4G carrier NAT and reverse proxies alive.
      socket.pingInterval = const Duration(seconds: 12);

      _socket = socket;
      _retryCount = 0;
      _setState(WsConnectionState.connected);

      _sub = socket.listen(
        _onRawMessage,
        onDone: _onDisconnected,
        onError: (_) => _onDisconnected(),
        cancelOnError: true,
      );

      _startHeartbeat();
    } catch (_) {
      _onDisconnected();
    }
  }

  void _onRawMessage(dynamic raw) {
    if (raw is! String || raw.isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final msg = WsMessage.fromJson(decoded);
      if (msg.type == 'event:fd' && msg.dataText.isNotEmpty) {
        _fd = msg.dataText;
        _completeFdWaiter(_fd);
      }
      _messageController.add(msg);
    } catch (_) {}
  }

  void _completeFdWaiter(String? value) {
    final c = _fdCompleter;
    if (c != null && !c.isCompleted) {
      c.complete(value);
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      final socket = _socket;
      if (socket != null && socket.readyState == WebSocket.open) {
        try {
          socket.add('ping');
        } catch (_) {}
      }
    });
  }

  void _onDisconnected() {
    _heartbeatTimer?.cancel();
    _fd = null;
    _completeFdWaiter(null);
    _setState(WsConnectionState.disconnected);
    if (_manualDisconnect || _activeProfile == null) return;

    _reconnectTimer?.cancel();
    final delaySec = (_retryCount < 5) ? (1 << _retryCount) * 2 : 30;
    _retryCount++;
    _reconnectTimer = Timer(Duration(seconds: delaySec), () {
      if (!_manualDisconnect && _activeProfile != null) {
        _openConnection();
      }
    });
  }

  Future<void> _closeSocketOnly() async {
    _heartbeatTimer?.cancel();
    await _sub?.cancel();
    _sub = null;
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
  }

  void _setState(WsConnectionState next) {
    if (_state == next) return;
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> dispose() async {
    await disconnect();
    await _messageController.close();
    await _stateController.close();
  }
}
