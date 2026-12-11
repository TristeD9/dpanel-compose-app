import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/server_profile.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/app_providers.dart';
import '../../core/ws/dpanel_ws_service.dart';
import '../compose/compose_providers.dart';

class ServerSettingsTab extends ConsumerStatefulWidget {
  const ServerSettingsTab({super.key});

  @override
  ConsumerState<ServerSettingsTab> createState() => _ServerSettingsTabState();
}

class _ServerSettingsTabState extends ConsumerState<ServerSettingsTab> {
  String? _switchingServerId;

  Future<void> _switchToServer(ServerProfile server) async {
    if (_switchingServerId != null) return;
    setState(() => _switchingServerId = server.id);
    try {
      await ref.read(serverSessionProvider.notifier).selectServer(server.id);
      ref.invalidate(composeListProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已切换到 ${server.name}')),
      );
    } on DpanelApiException catch (e) {
      if (!mounted) return;
      if (e.requiresTwoFa) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message)),
        );
        context.push('/server/connect', extra: server);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('切换失败: ${e.message}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      final msg = e.toString();
      if (msg.contains('未保存密码')) {
        context.push('/server/connect', extra: server);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('切换失败: $msg')),
        );
      }
    } finally {
      if (mounted) setState(() => _switchingServerId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final session = ref.watch(serverSessionProvider);
    final settings = ref.watch(appSettingsProvider);
    final wsState = ref.watch(wsConnectionStateProvider).value ??
        WsConnectionState.disconnected;
    final active = session.activeServer;

    final canvasColor =
        isDark ? const Color(0xFF0B0D12) : const Color(0xFFF5F6F8);
    final cardColor =
        isDark ? const Color(0xFF13161F) : const Color(0xFFFFFFFF);
    final borderColor =
        isDark ? const Color(0xFF222736) : const Color(0xFFE5E7EB);
    final primaryText =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final mutedText =
        isDark ? const Color(0xFF8B94A8) : const Color(0xFF64748B);
    final dangerColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);

    return Scaffold(
      backgroundColor: canvasColor,
      appBar: AppBar(
        backgroundColor: canvasColor,
        surfaceTintColor: Colors.transparent,
        title: const Text('服务器'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 108),
        children: [
          if (active != null) ...[
            _SectionHeader(title: '当前连接', color: mutedText),
            const SizedBox(height: 8),
            _GroupedCard(
              backgroundColor: cardColor,
              borderColor: borderColor,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF1E2433)
                                  : const Color(0xFF111827),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.dns_rounded,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  active.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                    color: primaryText,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  active.normalizedBaseUrl,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _WsStatusPill(state: wsState, isDark: isDark),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          _MetaChip(
                            icon: Icons.person_outline_rounded,
                            label: active.username,
                            isDark: isDark,
                          ),
                          if (session.displayEnvName.isNotEmpty)
                            _MetaChip(
                              icon: Icons.hub_outlined,
                              label: session.displayEnvName,
                              isDark: isDark,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, thickness: 1, color: borderColor),
                IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () =>
                              context.push('/server/connect', extra: active),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.tune_rounded,
                                  size: 16,
                                  color: primaryText.withValues(alpha: 0.8),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '编辑连接',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: primaryText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      VerticalDivider(
                        width: 1,
                        thickness: 1,
                        color: borderColor,
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: () => _confirmLogout(context, ref, active),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.logout_rounded,
                                  size: 16,
                                  color: dangerColor,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '退出登录',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: dangerColor,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
          ],

          _SectionHeader(
            title: '已保存实例 (${session.servers.length})',
            color: mutedText,
            trailing: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => context.push('/server/connect'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 16, color: primaryText),
                    const SizedBox(width: 2),
                    Text(
                      '添加',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (session.servers.isEmpty)
            _GroupedCard(
              backgroundColor: cardColor,
              borderColor: borderColor,
              children: [
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      Text('暂未保存服务器', style: TextStyle(color: mutedText)),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () => context.push('/server/connect'),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('连接 DPanel'),
                      ),
                    ],
                  ),
                ),
              ],
            )
          else
            _GroupedCard(
              backgroundColor: cardColor,
              borderColor: borderColor,
              children: [
                for (var i = 0; i < session.servers.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: borderColor,
                      indent: 16,
                    ),
                  _ServerRowTile(
                    server: session.servers[i],
                    isActive: session.servers[i].id == active?.id,
                    switching: _switchingServerId == session.servers[i].id,
                    primaryText: primaryText,
                    mutedText: mutedText,
                    onTap: session.servers[i].id == active?.id
                        ? null
                        : () => _switchToServer(session.servers[i]),
                    onAction: (action) async {
                      final server = session.servers[i];
                      if (action == 'edit') {
                        context.push('/server/connect', extra: server);
                      } else if (action == 'logout') {
                        await _confirmLogout(context, ref, server);
                      } else if (action == 'delete') {
                        await _confirmDelete(context, ref, server);
                      }
                    },
                  ),
                ],
              ],
            ),

          const SizedBox(height: 22),
          _SectionHeader(title: '偏好设置', color: mutedText),
          const SizedBox(height: 8),
          _GroupedCard(
            backgroundColor: cardColor,
            borderColor: borderColor,
            children: [
              SwitchListTile.adaptive(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
                title: Text(
                  '剪贴板 Compose 识别',
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w500,
                    color: primaryText,
                  ),
                ),
                subtitle: Text(
                  '返回 App 时自动检测 YAML 或仓库链接',
                  style: TextStyle(fontSize: 12, color: mutedText),
                ),
                value: settings.clipboardAutoDetect,
                onChanged: (v) => ref
                    .read(appSettingsProvider.notifier)
                    .setClipboardAutoDetect(v),
              ),
              Divider(height: 1, thickness: 1, color: borderColor, indent: 16),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '主题外观',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        color: primaryText,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _ThemeSegmentBar(
                      selected: settings.themeMode,
                      isDark: isDark,
                      onChanged: (m) =>
                          ref.read(appSettingsProvider.notifier).setThemeMode(m),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, thickness: 1, color: borderColor, indent: 16),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'YAML 编辑器字号',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w500,
                              color: primaryText,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${settings.editorFontSize.toStringAsFixed(1)} sp',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w600,
                            color: mutedText,
                          ),
                        ),
                      ],
                    ),
                    Slider(
                      min: 11,
                      max: 19,
                      divisions: 16,
                      value: settings.editorFontSize,
                      onChanged: (v) => ref
                          .read(appSettingsProvider.notifier)
                          .setEditorFontSize(v),
                    ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0C0F16)
                            : const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: borderColor),
                      ),
                      child: Text(
                        'ports: ["\${HTTP_PORT:-8080}:80"]',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: settings.editorFontSize,
                          color: primaryText.withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 22),
          Center(
            child: Text(
              'DCompose v0.18.0',
              style: TextStyle(
                fontSize: 12,
                fontFamily: 'monospace',
                color: mutedText.withValues(alpha: 0.75),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmLogout(
    BuildContext context,
    WidgetRef ref,
    ServerProfile server,
  ) async {
    var forgetPassword = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('退出「${server.name}」？'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('将断开当前连接并清除登录凭证，返回登录页。'),
              const SizedBox(height: 8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('同时清除本机保存的密码'),
                value: forgetPassword,
                onChanged: (v) =>
                    setDialogState(() => forgetPassword = v ?? false),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('退出登录'),
            ),
          ],
        ),
      ),
    );

    if (confirmed == true) {
      await ref
          .read(serverSessionProvider.notifier)
          .logoutCurrentServer(forgetPassword: forgetPassword);
      if (context.mounted) {
        context.go('/server/connect');
      }
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    ServerProfile server,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除服务器配置？'),
        content: Text('将从本机移除「${server.name}」的登录信息，不影响服务端容器。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(serverSessionProvider.notifier).deleteServer(server.id);
      if (context.mounted &&
          !ref.read(serverSessionProvider).isAuthenticated) {
        context.go('/server/connect');
      }
    }
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    required this.color,
    this.trailing,
  });

  final String title;
  final Color color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: color,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}

class _GroupedCard extends StatelessWidget {
  const _GroupedCard({
    required this.backgroundColor,
    required this.borderColor,
    required this.children,
  });

  final Color backgroundColor;
  final Color borderColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.icon,
    required this.label,
    required this.isDark,
  });

  final IconData icon;
  final String label;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF1B202E) : const Color(0xFFF1F5F9);
    final fg = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF334155);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg.withValues(alpha: 0.75)),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WsStatusPill extends StatelessWidget {
  const _WsStatusPill({required this.state, required this.isDark});

  final WsConnectionState state;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final (dot, bg, fg, label) = switch (state) {
      WsConnectionState.connected => (
          const Color(0xFF10B981),
          isDark
              ? const Color(0xFF10B981).withValues(alpha: 0.16)
              : const Color(0xFFECFDF5),
          isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
          'WS 在线',
        ),
      WsConnectionState.connecting => (
          const Color(0xFFF59E0B),
          isDark
              ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
              : const Color(0xFFFEF3C7),
          isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
          '连接中',
        ),
      WsConnectionState.disconnected => (
          const Color(0xFF94A3B8),
          isDark
              ? const Color(0xFF94A3B8).withValues(alpha: 0.14)
              : const Color(0xFFF1F5F9),
          isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
          'WS 离线',
        ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(
              color: fg,
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _ServerRowTile extends StatelessWidget {
  const _ServerRowTile({
    required this.server,
    required this.isActive,
    required this.switching,
    required this.primaryText,
    required this.mutedText,
    required this.onTap,
    required this.onAction,
  });

  final ServerProfile server;
  final bool isActive;
  final bool switching;
  final Color primaryText;
  final Color mutedText;
  final VoidCallback? onTap;
  final void Function(String action) onAction;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: switching ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
        child: Row(
          children: [
            if (switching)
              const SizedBox(
                width: 19,
                height: 19,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(
                isActive
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                size: 19,
                color: isActive ? const Color(0xFF10B981) : mutedText,
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          server.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                      ),
                      if (isActive) ...[
                        const SizedBox(width: 6),
                        Text(
                          '当前',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF10B981),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${server.normalizedBaseUrl} · ${server.username}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontFamily: 'monospace',
                      color: mutedText,
                    ),
                  ),
                ],
              ),
            ),
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, size: 19, color: mutedText),
              onSelected: onAction,
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('编辑连接')),
                if (isActive)
                  const PopupMenuItem(value: 'logout', child: Text('退出登录')),
                const PopupMenuItem(value: 'delete', child: Text('删除服务器')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ThemeSegmentBar extends StatelessWidget {
  const _ThemeSegmentBar({
    required this.selected,
    required this.isDark,
    required this.onChanged,
  });

  final ThemeMode selected;
  final bool isDark;
  final ValueChanged<ThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final trackBg = isDark ? const Color(0xFF0C0F16) : const Color(0xFFF1F5F9);
    final activeBg = isDark ? const Color(0xFF23293A) : const Color(0xFFFFFFFF);
    final activeFg = isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final idleFg = isDark ? const Color(0xFF8B94A8) : const Color(0xFF64748B);

    const options = [
      (ThemeMode.system, '跟随系统'),
      (ThemeMode.light, '浅色'),
      (ThemeMode.dark, '深色'),
    ];

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackBg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: options.map((entry) {
          final (mode, label) = entry;
          final isSelected = selected == mode;
          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(mode),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected ? activeBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: isSelected && !isDark
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                alignment: Alignment.center,
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                    color: isSelected ? activeFg : idleFg,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
