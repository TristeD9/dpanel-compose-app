import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/compose/clipboard_sniffer.dart';
import '../../features/compose/compose_detail_page.dart';
import '../../features/compose/compose_list_tab.dart';
import '../../features/container/container_detail_page.dart';
import '../../features/container/container_list_tab.dart';
import '../../features/container/container_log_page.dart';
import '../../features/container/container_terminal_page.dart';
import '../../features/editor/compose_editor_page.dart';
import '../../features/image/image_detail_page.dart';
import '../../features/image/image_list_tab.dart';
import '../../features/logs/compose_log_page.dart';
import '../../features/server/server_connect_page.dart';
import '../../features/server/server_settings_tab.dart';
import '../models/compose_models.dart';
import '../models/container_models.dart';
import '../models/image_models.dart';
import '../models/server_profile.dart';
import '../providers/app_providers.dart';
import '../theme/app_theme.dart';

class _RouterRefreshNotifier extends ChangeNotifier {
  void refresh() => notifyListeners();
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final refreshNotifier = _RouterRefreshNotifier();
  ref.listen<ServerSessionState>(serverSessionProvider, (prev, next) {
    if (prev?.initialized != next.initialized ||
        prev?.isAuthenticated != next.isAuthenticated ||
        prev?.activeServerId != next.activeServerId) {
      refreshNotifier.refresh();
    }
  });
  ref.onDispose(refreshNotifier.dispose);

  return GoRouter(
    initialLocation: '/compose',
    refreshListenable: refreshNotifier,
    redirect: (context, state) {
      final session = ref.read(serverSessionProvider);
      if (!session.initialized) return null;
      final isAuthed = session.isAuthenticated;
      final onConnect = state.matchedLocation == '/server/connect';
      if (!isAuthed && !onConnect) {
        return '/server/connect';
      }
      return null;
    },
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return _HomeShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/compose',
                builder: (context, state) => const ComposeListTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/containers',
                builder: (context, state) => const ContainerListTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/images',
                builder: (context, state) => const ImageListTab(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (context, state) => const ServerSettingsTab(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/server/connect',
        builder: (context, state) {
          final existing = state.extra is ServerProfile
              ? state.extra as ServerProfile
              : null;
          return ServerConnectPage(existing: existing);
        },
      ),
      GoRoute(
        path: '/compose/:id',
        builder: (context, state) {
          final id = Uri.decodeComponent(state.pathParameters['id'] ?? '');
          return ComposeDetailPage(apiId: id);
        },
      ),
      GoRoute(
        path: '/compose/:id/logs',
        builder: (context, state) {
          final id = Uri.decodeComponent(state.pathParameters['id'] ?? '');
          return ComposeLogPage(apiId: id);
        },
      ),
      GoRoute(
        path: '/container/:id',
        builder: (context, state) {
          final id = Uri.decodeComponent(state.pathParameters['id'] ?? '');
          final summary = state.extra is DockerContainerItem
              ? state.extra as DockerContainerItem
              : null;
          return ContainerDetailPage(containerId: id, summary: summary);
        },
      ),
      GoRoute(
        path: '/container/:id/terminal',
        builder: (context, state) => ContainerTerminalPage(
          containerId: state.pathParameters['id']!,
          containerName: state.extra is String ? state.extra as String : null,
        ),
      ),
      GoRoute(
        path: '/container/:id/logs',
        builder: (context, state) {
          final id = Uri.decodeComponent(state.pathParameters['id'] ?? '');
          final name = state.extra is String ? state.extra as String : null;
          return ContainerLogPage(containerId: id, containerName: name);
        },
      ),
      GoRoute(
        path: '/image/:id',
        builder: (context, state) {
          final id = Uri.decodeComponent(state.pathParameters['id'] ?? '');
          final summary = state.extra is DockerImageItem
              ? state.extra as DockerImageItem
              : null;
          return ImageDetailPage(imageId: id, summary: summary);
        },
      ),
      GoRoute(
        path: '/editor',
        builder: (context, state) {
          final extra = state.extra is Map
              ? state.extra as Map<String, dynamic>
              : const <String, dynamic>{};
          return ComposeEditorPage(
            editDetail: extra['editDetail'] is ComposeDetailResponse
                ? extra['editDetail'] as ComposeDetailResponse
                : null,
            clipboardCandidate:
                extra['clipboardCandidate'] is ClipboardComposeCandidate
                    ? extra['clipboardCandidate'] as ClipboardComposeCandidate
                    : null,
            initialName: extra['initialName'] is String
                ? extra['initialName'] as String
                : null,
            initialTitle: extra['initialTitle'] is String
                ? extra['initialTitle'] as String
                : null,
            initialYaml: extra['initialYaml'] is String
                ? extra['initialYaml'] as String
                : null,
            openRemoteImport: extra['openRemoteImport'] == true,
            initialTab: extra['initialTab'] is int
                ? extra['initialTab'] as int
                : 0,
          );
        },
      ),
    ],
  );
});

class _HomeShell extends StatelessWidget {
  const _HomeShell({required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(child: navigationShell),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: HomeBarLayout.bottomGap),
                child: Center(
                  child: LiquidGlassTabBar(
                    selectedIndex: navigationShell.currentIndex,
                    onSelected: (idx) {
                      navigationShell.goBranch(
                        idx,
                        initialLocation: idx == navigationShell.currentIndex,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class LiquidGlassTabBar extends StatelessWidget {
  const LiquidGlassTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const double barHeight = HomeBarLayout.height;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final pillWidth = math.min(356.0, screenWidth - 24);

    final activeColor = SongPorcelainTheme.tabAccent(selectedIndex, isDark);
    final idleColor =
        isDark ? const Color(0xFFD6DEE8) : const Color(0xFF334155);

    const tabs = [
      (Icons.layers_outlined, Icons.layers_rounded, 'Compose'),
      (Icons.view_in_ar_outlined, Icons.view_in_ar_rounded, '容器'),
      (Icons.inventory_2_outlined, Icons.inventory_2_rounded, '镜像'),
      (Icons.dns_outlined, Icons.dns_rounded, '服务器'),
    ];
    final clampedIdx = selectedIndex.clamp(0, tabs.length - 1);
    final alignmentX =
        tabs.length <= 1 ? 0.0 : -1.0 + 2.0 * (clampedIdx / (tabs.length - 1));

    return RepaintBoundary(
      child: SizedBox(
        width: pillWidth,
        height: barHeight,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(barHeight / 2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.44 : 0.12),
                blurRadius: 24,
                spreadRadius: -2,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.05),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(barHeight / 2),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: CustomPaint(
                foregroundPainter: _LiquidGlassRimPainter(
                  isDark: isDark,
                  radius: barHeight / 2,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: isDark
                          ? [
                              const Color(0xFF232A3B).withValues(alpha: 0.62),
                              const Color(0xFF151A26).withValues(alpha: 0.48),
                              const Color(0xFF1E2536).withValues(alpha: 0.56),
                            ]
                          : [
                              Colors.white.withValues(alpha: 0.62),
                              Colors.white.withValues(alpha: 0.40),
                              Colors.white.withValues(alpha: 0.52),
                            ],
                      stops: const [0.0, 0.52, 1.0],
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Stack(
                      children: [
                        // Sliding translucent liquid glass indicator bubble
                        AnimatedAlign(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment(alignmentX, 0),
                          child: FractionallySizedBox(
                            widthFactor: 1 / tabs.length,
                            heightFactor: 1.0,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  (barHeight - 8) / 2,
                                ),
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: isDark
                                      ? [
                                          activeColor.withValues(alpha: 0.24),
                                          activeColor.withValues(alpha: 0.11),
                                        ]
                                      : [
                                          Color.alphaBlend(
                                            activeColor.withValues(alpha: 0.12),
                                            Colors.white.withValues(alpha: 0.80),
                                          ),
                                          Color.alphaBlend(
                                            activeColor.withValues(alpha: 0.08),
                                            const Color(0xFFF1F5F9)
                                                .withValues(alpha: 0.56),
                                          ),
                                        ],
                                ),
                                border: Border.all(
                                  color: isDark
                                      ? activeColor.withValues(alpha: 0.34)
                                      : Colors.white.withValues(alpha: 0.88),
                                  width: 0.9,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: isDark ? 0.22 : 0.06,
                                    ),
                                    blurRadius: 8,
                                    offset: const Offset(0, 2),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Tab items
                        Row(
                          children: [
                            for (var i = 0; i < tabs.length; i++)
                              Expanded(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () => onSelected(i),
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      AnimatedScale(
                                        duration:
                                            const Duration(milliseconds: 200),
                                        curve: Curves.easeOutCubic,
                                        scale: selectedIndex == i ? 1.04 : 0.96,
                                        child: Icon(
                                          selectedIndex == i
                                              ? tabs[i].$2
                                              : tabs[i].$1,
                                          size: 21,
                                          color: selectedIndex == i
                                              ? activeColor
                                              : idleColor,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        tabs[i].$3,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11,
                                          height: 1.1,
                                          fontWeight: selectedIndex == i
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: selectedIndex == i
                                              ? activeColor
                                              : idleColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Paints the signature Liquid Glass specular rim refraction and inner top sheen.
class _LiquidGlassRimPainter extends CustomPainter {
  const _LiquidGlassRimPainter({
    required this.isDark,
    required this.radius,
  });

  final bool isDark;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final outerRRect = RRect.fromRectAndRadius(
      rect.deflate(0.7),
      Radius.circular(radius - 0.7),
    );

    // Subtle luminous inner edge glow (simulates curved glass refraction).
    final innerGlowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.0
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.16),
                Colors.white.withValues(alpha: 0.02),
                Colors.white.withValues(alpha: 0.10),
              ]
            : [
                Colors.white.withValues(alpha: 0.85),
                Colors.white.withValues(alpha: 0.15),
                Colors.white.withValues(alpha: 0.65),
              ],
      ).createShader(rect);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        rect.deflate(1.8),
        Radius.circular(radius - 1.8),
      ),
      innerGlowPaint,
    );

    // Crisp outer specular rim border with directional highlight.
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.34),
                Colors.white.withValues(alpha: 0.08),
                Colors.white.withValues(alpha: 0.24),
              ]
            : [
                Colors.white.withValues(alpha: 0.96),
                Colors.white.withValues(alpha: 0.45),
                Colors.white.withValues(alpha: 0.88),
              ],
      ).createShader(rect);
    canvas.drawRRect(outerRRect, rimPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGlassRimPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.radius != radius;
}
