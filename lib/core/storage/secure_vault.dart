import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../models/server_profile.dart';

class SecureVault {
  SecureVault({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(),
            );

  static const _serversKey = 'dcompose_servers_v1';
  static const _activeServerIdKey = 'dcompose_active_server_id_v1';

  final FlutterSecureStorage _storage;

  Future<List<ServerProfile>> loadServers() async {
    try {
      final raw = await _storage.read(key: _serversKey);
      if (raw == null || raw.isEmpty) return const [];
      return ServerProfile.decodeList(raw);
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveServers(List<ServerProfile> servers) async {
    await _storage.write(
      key: _serversKey,
      value: ServerProfile.encodeList(servers),
    );
  }

  Future<String?> loadActiveServerId() async {
    try {
      return await _storage.read(key: _activeServerIdKey);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveActiveServerId(String? id) async {
    if (id == null || id.isEmpty) {
      await _storage.delete(key: _activeServerIdKey);
    } else {
      await _storage.write(key: _activeServerIdKey, value: id);
    }
  }
}
