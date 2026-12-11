import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/compose_models.dart';
import '../models/server_profile.dart';
import '../network/dpanel_api_client.dart';
import '../storage/preferences_store.dart';
import '../storage/secure_vault.dart';
import '../ws/dpanel_ws_service.dart';

final secureVaultProvider = Provider<SecureVault>((ref) => SecureVault());

final preferencesStoreProvider = Provider<PreferencesStore>(
  (ref) => PreferencesStore(),
);

final wsServiceProvider = Provider<DpanelWsService>((ref) {
  final service = DpanelWsService();
  ref.onDispose(() {
    service.dispose();
  });
  return service;
});

final wsConnectionStateProvider = StreamProvider<WsConnectionState>((ref) async* {
  final ws = ref.watch(wsServiceProvider);
  yield ws.state;
  yield* ws.connectionStates;
});

class AppSettingsState {
  const AppSettingsState({
    this.themeMode = ThemeMode.system,
    this.editorFontSize = 13.5,
    this.clipboardAutoDetect = true,
  });

  final ThemeMode themeMode;
  final double editorFontSize;
  final bool clipboardAutoDetect;

  AppSettingsState copyWith({
    ThemeMode? themeMode,
    double? editorFontSize,
    bool? clipboardAutoDetect,
  }) {
    return AppSettingsState(
      themeMode: themeMode ?? this.themeMode,
      editorFontSize: editorFontSize ?? this.editorFontSize,
      clipboardAutoDetect: clipboardAutoDetect ?? this.clipboardAutoDetect,
    );
  }
}

class AppSettingsNotifier extends Notifier<AppSettingsState> {
  @override
  AppSettingsState build() {
    _load();
    return const AppSettingsState();
  }

  Future<void> _load() async {
    final store = ref.read(preferencesStoreProvider);
    final theme = await store.loadThemeMode();
    final fontSize = await store.loadEditorFontSize();
    final clipboard = await store.loadClipboardAutoDetect();
    state = AppSettingsState(
      themeMode: theme,
      editorFontSize: fontSize,
      clipboardAutoDetect: clipboard,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    await ref.read(preferencesStoreProvider).saveThemeMode(mode);
  }

  Future<void> setEditorFontSize(double size) async {
    final clamped = size.clamp(11.0, 20.0);
    state = state.copyWith(editorFontSize: clamped);
    await ref.read(preferencesStoreProvider).saveEditorFontSize(clamped);
  }

  Future<void> setClipboardAutoDetect(bool enabled) async {
    state = state.copyWith(clipboardAutoDetect: enabled);
    await ref.read(preferencesStoreProvider).saveClipboardAutoDetect(enabled);
  }
}

final appSettingsProvider =
    NotifierProvider<AppSettingsNotifier, AppSettingsState>(
  AppSettingsNotifier.new,
);

class ServerSessionState {
  const ServerSessionState({
    this.initialized = false,
    this.servers = const [],
    this.activeServerId,
    this.envs = const [],
    this.currentEnvName = '',
    this.currentEnvTitle = '',
    this.switchingEnv = false,
    this.clientRevision = 0,
  });

  final bool initialized;
  final List<ServerProfile> servers;
  final String? activeServerId;
  final List<DockerEnvInfo> envs;
  final String currentEnvName;
  final String currentEnvTitle;
  final bool switchingEnv;
  final int clientRevision;

  ServerProfile? get activeServer {
    if (activeServerId == null || activeServerId!.isEmpty) return null;
    for (final s in servers) {
      if (s.id == activeServerId) return s;
    }
    return null;
  }

  bool get isAuthenticated =>
      activeServer != null && (activeServer!.token?.isNotEmpty ?? false);

  String get displayEnvName =>
      currentEnvTitle.isNotEmpty ? currentEnvTitle : (currentEnvName.isNotEmpty ? currentEnvName : 'local');

  ServerSessionState copyWith({
    bool? initialized,
    List<ServerProfile>? servers,
    String? activeServerId,
    bool clearActiveServer = false,
    List<DockerEnvInfo>? envs,
    String? currentEnvName,
    String? currentEnvTitle,
    bool? switchingEnv,
    int? clientRevision,
  }) {
    return ServerSessionState(
      initialized: initialized ?? this.initialized,
      servers: servers ?? this.servers,
      activeServerId:
          clearActiveServer ? null : (activeServerId ?? this.activeServerId),
      envs: envs ?? this.envs,
      currentEnvName: currentEnvName ?? this.currentEnvName,
      currentEnvTitle: currentEnvTitle ?? this.currentEnvTitle,
      switchingEnv: switchingEnv ?? this.switchingEnv,
      clientRevision: clientRevision ?? this.clientRevision,
    );
  }
}

class ServerSessionNotifier extends Notifier<ServerSessionState> {
  DpanelApiClient? _client;

  DpanelApiClient? get client => _client;

  @override
  ServerSessionState build() {
    ref.onDispose(() {
      _client?.close();
    });
    _bootstrap();
    return const ServerSessionState();
  }

  Future<void> _bootstrap() async {
    final vault = ref.read(secureVaultProvider);
    final servers = await vault.loadServers();
    var activeId = await vault.loadActiveServerId();
    if (activeId != null && !servers.any((s) => s.id == activeId)) {
      activeId = null;
    }

    ServerProfile? active;
    if (activeId != null) {
      for (final s in servers) {
        if (s.id == activeId) {
          active = s;
          break;
        }
      }
    }

    final hasValidActive = active != null && (active.token?.isNotEmpty ?? false);
    if (hasValidActive) {
      _attachClient(active);
    }

    state = state.copyWith(
      initialized: true,
      servers: servers,
      activeServerId: activeId,
      clearActiveServer: activeId == null,
      clientRevision: hasValidActive ? state.clientRevision + 1 : state.clientRevision,
    );

    if (hasValidActive) {
      ref.read(wsServiceProvider).connect(active);
      await refreshEnvs();
    }
  }

  void _attachClient(ServerProfile profile) {
    _client?.close();
    final ws = ref.read(wsServiceProvider);
    _client = DpanelApiClient(
      profile: profile,
      fdGetter: () => ws.currentFd,
      onTokenUpdated: (serverId, newToken) async {
        await _persistToken(serverId, newToken);
      },
    );
  }

  Future<void> _persistToken(String serverId, String newToken) async {
    final updated = state.servers
        .map((s) => s.id == serverId ? s.copyWith(token: newToken) : s)
        .toList();
    state = state.copyWith(servers: updated);
    await ref.read(secureVaultProvider).saveServers(updated);

    final active = state.activeServer;
    if (active != null && active.id == serverId) {
      _client?.updateProfile(active);
      await ref.read(wsServiceProvider).connect(active);
    }
  }

  /// Authenticates with DPanel, persists the profile, and switches to it.
  Future<ServerProfile> saveAndConnectServer(
    ServerProfile draft, {
    String twoFaCode = '',
  }) async {
    final tempClient = DpanelApiClient(profile: draft);
    try {
      final token = await tempClient.login(
        username: draft.username,
        password: draft.password,
        code: twoFaCode,
      );
      final saved = draft.copyWith(token: token);
      final exists = state.servers.any((s) => s.id == saved.id);
      final nextServers = exists
          ? state.servers.map((s) => s.id == saved.id ? saved : s).toList()
          : [...state.servers, saved];

      // Attach the fresh Dio client BEFORE updating state so downstream providers
      // never see a closed client even when editing the currently active server.
      _attachClient(saved);
      state = state.copyWith(
        servers: nextServers,
        activeServerId: saved.id,
        envs: const [],
        currentEnvName: '',
        currentEnvTitle: '',
        clientRevision: state.clientRevision + 1,
      );

      final vault = ref.read(secureVaultProvider);
      await vault.saveServers(nextServers);
      await vault.saveActiveServerId(saved.id);

      await ref.read(wsServiceProvider).connect(saved);
      await refreshEnvs();
      return saved;
    } finally {
      tempClient.close();
    }
  }

  Future<void> selectServer(String serverId) async {
    if (serverId == state.activeServerId &&
        _client != null &&
        state.isAuthenticated) {
      return;
    }
    var target = state.servers.firstWhere((s) => s.id == serverId);
    var nextServers = state.servers;

    // Authenticate BEFORE switching activeServerId so GoRouter never flashes to login.
    if (target.token == null || target.token!.isEmpty) {
      if (target.password.isEmpty) {
        throw const _RequiresManualLoginException('该实例未保存密码，请重新登录');
      }
      final tempClient = DpanelApiClient(profile: target);
      try {
        final token = await tempClient.login(
          username: target.username,
          password: target.password,
        );
        target = target.copyWith(token: token);
        nextServers = state.servers
            .map((s) => s.id == target.id ? target : s)
            .toList();
      } finally {
        tempClient.close();
      }
    }

    _attachClient(target);
    state = state.copyWith(
      servers: nextServers,
      activeServerId: target.id,
      envs: const [],
      currentEnvName: '',
      currentEnvTitle: '',
      clientRevision: state.clientRevision + 1,
    );

    final vault = ref.read(secureVaultProvider);
    await vault.saveServers(nextServers);
    await vault.saveActiveServerId(target.id);

    await ref.read(wsServiceProvider).connect(target);
    await refreshEnvs();
  }

  Future<void> logoutCurrentServer({
    bool forgetPassword = false,
  }) async {
    final active = state.activeServer;
    if (active == null) return;

    final nextServers = state.servers.map((s) {
      if (s.id != active.id) return s;
      return s.copyWith(
        clearToken: true,
        password: forgetPassword ? '' : s.password,
      );
    }).toList();

    _client?.close();
    _client = null;
    await ref.read(wsServiceProvider).disconnect();

    state = state.copyWith(
      servers: nextServers,
      clearActiveServer: true,
      envs: const [],
      currentEnvName: '',
      currentEnvTitle: '',
      clientRevision: state.clientRevision + 1,
    );

    final vault = ref.read(secureVaultProvider);
    await vault.saveServers(nextServers);
    await vault.saveActiveServerId(null);
  }

  Future<void> deleteServer(String serverId) async {
    final nextServers = state.servers.where((s) => s.id != serverId).toList();
    final removingActive = state.activeServerId == serverId;
    final nextActiveId = removingActive
        ? (nextServers.isNotEmpty ? nextServers.first.id : null)
        : state.activeServerId;

    state = state.copyWith(
      servers: nextServers,
      activeServerId: nextActiveId,
      clearActiveServer: nextActiveId == null,
      envs: removingActive ? const [] : state.envs,
      currentEnvName: removingActive ? '' : state.currentEnvName,
      currentEnvTitle: removingActive ? '' : state.currentEnvTitle,
    );

    final vault = ref.read(secureVaultProvider);
    await vault.saveServers(nextServers);
    await vault.saveActiveServerId(nextActiveId);

    if (nextActiveId == null) {
      _client?.close();
      _client = null;
      await ref.read(wsServiceProvider).disconnect();
    } else if (removingActive) {
      final active = nextServers.firstWhere((s) => s.id == nextActiveId);
      _attachClient(active);
      state = state.copyWith(clientRevision: state.clientRevision + 1);
      await ref.read(wsServiceProvider).connect(active);
      await refreshEnvs();
    }
  }

  Future<void> refreshEnvs() async {
    final api = _client;
    if (api == null) return;
    try {
      final resp = await api.getEnvList();
      state = state.copyWith(
        envs: resp.list,
        currentEnvName: resp.currentName,
        currentEnvTitle: resp.currentTitle,
      );
    } catch (_) {
      // Keep previous env list on transient error.
    }
  }

  Future<void> switchEnv(String envName) async {
    final api = _client;
    if (api == null || envName == state.currentEnvName) return;
    state = state.copyWith(switchingEnv: true);
    try {
      await api.switchEnv(envName);
      await refreshEnvs();
    } finally {
      state = state.copyWith(switchingEnv: false);
    }
  }
}

final serverSessionProvider =
    NotifierProvider<ServerSessionNotifier, ServerSessionState>(
  ServerSessionNotifier.new,
);

final activeApiClientProvider = Provider<DpanelApiClient?>((ref) {
  ref.watch(
    serverSessionProvider.select((s) => (s.activeServerId, s.clientRevision)),
  );
  return ref.read(serverSessionProvider.notifier).client;
});

class _RequiresManualLoginException implements Exception {
  const _RequiresManualLoginException(this.message);
  final String message;

  @override
  String toString() => message;
}
