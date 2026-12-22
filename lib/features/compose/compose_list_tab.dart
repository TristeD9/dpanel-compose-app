import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/compose_models.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/switch_notice.dart';
import '../../core/ws/dpanel_ws_service.dart';
import '../logs/deploy_progress_sheet.dart';
import 'clipboard_sniffer.dart';
import 'compose_providers.dart';

class ComposeListTab extends ConsumerStatefulWidget {
  const ComposeListTab({super.key});

  @override
  ConsumerState<ComposeListTab> createState() => _ComposeListTabState();
}

class _ComposeListTabState extends ConsumerState<ComposeListTab> {
  ComposeFilter _filter = ComposeFilter.all;
  bool _searching = false;
  String? _loadingEditApiId;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(clipboardBannerProvider.notifier).checkClipboard();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final session = ref.watch(serverSessionProvider);
    final composeAsync = ref.watch(composeListProvider);
    final clipboardCandidate = ref.watch(clipboardBannerProvider);
    final wsState = ref.watch(wsConnectionStateProvider).value ??
        WsConnectionState.disconnected;

    final palette = SongPorcelainTheme.compose(isDark);
    final canvasColor = palette.canvasBg;
    final cardColor = palette.cardBg;
    final borderColor = palette.border;
    final mutedText = palette.mutedText;
    final primaryText = palette.primaryText;

    final wsDotColor = switch (wsState) {
      WsConnectionState.connected =>
        isDark ? const Color(0xFF5CB8A3) : const Color(0xFF2A6F60),
      WsConnectionState.connecting => const Color(0xFFD49B4B),
      WsConnectionState.disconnected => const Color(0xFF94A3B8),
    };

    return Scaffold(
      backgroundColor: canvasColor,
      appBar: AppBar(
        backgroundColor: canvasColor,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 14,
        title: _searching
            ? Container(
                height: 38,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: cardColor,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: borderColor),
                ),
                alignment: Alignment.center,
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  style: TextStyle(fontSize: 14, color: primaryText),
                  decoration: InputDecoration(
                    hintText: '搜索名称或备注...',
                    hintStyle: TextStyle(fontSize: 13.5, color: mutedText),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    filled: false,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              )
            : Row(
                children: [
                  Flexible(
                    child: _TopSwitcherPill(
                      dotColor: wsDotColor,
                      label: session.activeServer?.name ?? '未连接',
                      backgroundColor: cardColor,
                      borderColor: borderColor,
                      textColor: primaryText,
                      onTap: () => _showServerSwitcher(context),
                    ),
                  ),
                  if (session.envs.length > 1) ...[
                    const SizedBox(width: 7),
                    Flexible(
                      child: _TopSwitcherPill(
                        icon: Icons.hub_outlined,
                        label: session.switchingEnv
                            ? '切换中'
                            : session.displayEnvName,
                        backgroundColor: isDark
                            ? const Color(0xFF192030)
                            : const Color(0xFFECEFF4),
                        borderColor: Colors.transparent,
                        textColor: primaryText,
                        onTap: session.switchingEnv
                            ? null
                            : () => _showEnvSwitcher(context),
                      ),
                    ),
                  ],
                ],
              ),
        actions: [
          _HeaderIconBtn(
            tooltip: _searching ? '关闭搜索' : '搜索',
            icon: _searching ? Icons.close_rounded : Icons.search_rounded,
            color: primaryText,
            onTap: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) _searchCtrl.clear();
              });
            },
          ),
          _HeaderIconBtn(
            tooltip: '刷新',
            icon: Icons.refresh_rounded,
            color: primaryText,
            onTap: () {
              ref.read(serverSessionProvider.notifier).refreshEnvs();
              ref.read(composeListProvider.notifier).refresh();
              ref.read(clipboardBannerProvider.notifier).checkClipboard();
            },
          ),
          _HeaderIconBtn(
            tooltip: '新建 Compose',
            icon: Icons.add_rounded,
            color: primaryText,
            onTap: () => _showQuickCreateSheet(context),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          await ref.read(serverSessionProvider.notifier).refreshEnvs();
          await ref.read(composeListProvider.notifier).refresh();
        },
        child: composeAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                const SizedBox(height: 80),
                Icon(
                  Icons.cloud_off_rounded,
                  size: 44,
                  color: mutedText,
                ),
                const SizedBox(height: 12),
                Text(
                  err.toString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: primaryText, fontSize: 14),
                ),
                const SizedBox(height: 16),
                Center(
                  child: FilledButton.icon(
                    onPressed: () =>
                        ref.read(composeListProvider.notifier).refresh(),
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('重新加载'),
                  ),
                ),
              ],
            ),
            data: (resp) {
              final all = resp.list;
              // Pre-group containers once in O(M) so card builds are O(1).
              final containersByProject = <String, List<ComposeContainerItem>>{};
              for (final c in resp.containerList) {
                (containersByProject[c.project] ??= []).add(c);
              }

              int runningCount = 0;
              int stoppedCount = 0;
              int waitingCount = 0;
              int errorCount = 0;
              for (final item in all) {
                switch (item.setting.visualState) {
                  case ComposeVisualState.running:
                  case ComposeVisualState.deploying:
                    runningCount++;
                  case ComposeVisualState.stopped:
                    stoppedCount++;
                  case ComposeVisualState.waiting:
                    waitingCount++;
                  case ComposeVisualState.error:
                    errorCount++;
                }
              }

              final query = _searchCtrl.text.trim().toLowerCase();
              final filtered = <ComposeItem>[];
              for (final item in all) {
                if (query.isNotEmpty &&
                    !item.name.toLowerCase().contains(query) &&
                    !item.title.toLowerCase().contains(query)) {
                  continue;
                }
                final match = switch (_filter) {
                  ComposeFilter.all => true,
                  ComposeFilter.running => item.setting.isRunning ||
                      item.setting.isDeploying,
                  ComposeFilter.stopped => item.setting.isStopped,
                  ComposeFilter.waiting => item.setting.isWaiting,
                  ComposeFilter.error => item.setting.isError,
                };
                if (match) filtered.add(item);
              }

              return CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (clipboardCandidate != null)
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                      sliver: SliverToBoxAdapter(
                        child: _ClipboardImportBanner(
                          candidate: clipboardCandidate,
                          onDismiss: () => ref
                              .read(clipboardBannerProvider.notifier)
                              .dismissCurrent(),
                          onImport: () async {
                            final candidate = clipboardCandidate;
                            ref
                                .read(clipboardBannerProvider.notifier)
                                .dismissCurrent();
                            final changed = await context.push<bool>(
                              '/editor',
                              extra: {'clipboardCandidate': candidate},
                            );
                            if (changed == true) {
                              ref.read(composeListProvider.notifier).refresh();
                            }
                          },
                        ),
                      ),
                    ),
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          Expanded(
                            child: _StatusFilterPill(
                              label: '全部',
                              count: all.length,
                              selected: _filter == ComposeFilter.all,
                              onTap: () =>
                                  setState(() => _filter = ComposeFilter.all),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _StatusFilterPill(
                              label: '运行中',
                              count: runningCount,
                              dotColor: isDark
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFF0F9D68),
                              selected: _filter == ComposeFilter.running,
                              onTap: () => setState(
                                () => _filter = ComposeFilter.running,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _StatusFilterPill(
                              label: '已停止',
                              count: stoppedCount,
                              dotColor: isDark
                                  ? const Color(0xFFE4B363)
                                  : const Color(0xFFC97A1D),
                              selected: _filter == ComposeFilter.stopped,
                              onTap: () => setState(
                                () => _filter = ComposeFilter.stopped,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _StatusFilterPill(
                              label: '未部署',
                              count: waitingCount,
                              dotColor: const Color(0xFF9C9991),
                              selected: _filter == ComposeFilter.waiting,
                              onTap: () => setState(
                                () => _filter = ComposeFilter.waiting,
                              ),
                            ),
                          ),
                          if (errorCount > 0) ...[
                            const SizedBox(width: 6),
                            Expanded(
                              child: _StatusFilterPill(
                                label: '异常',
                                count: errorCount,
                                dotColor: isDark
                                    ? const Color(0xFFF07B72)
                                    : const Color(0xFFC23B2B),
                                selected: _filter == ComposeFilter.error,
                                onTap: () => setState(
                                  () => _filter = ComposeFilter.error,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (filtered.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 32,
                          vertical: 48,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.layers_clear_outlined,
                              size: 42,
                              color: mutedText.withValues(alpha: 0.7),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              all.isEmpty ? '当前环境还没有 Compose 项目' : '没有匹配的项目',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: primaryText,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '点击右下角「新建」或复制一段 YAML 即可快速导入',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: mutedText),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 152),
                      sliver: SliverList.builder(
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          final containers =
                              containersByProject[item.name] ?? const [];
                          return RepaintBoundary(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: _ComposeCard(
                                item: item,
                                containers: containers,
                                loadingEdit: _loadingEditApiId == item.apiId,
                                onOpenDetail: () async {
                                  final encoded =
                                      Uri.encodeComponent(item.apiId);
                                  await context.push('/compose/$encoded');
                                  ref
                                      .read(composeListProvider.notifier)
                                      .refresh();
                                },
                                onQuickDeploy: () =>
                                    _quickDeploy(context, item),
                                onQuickCtrl: (op, label) => _quickCtrl(
                                  context,
                                  item,
                                  containers,
                                  op,
                                  label,
                                ),
                                onOpenLogs: () {
                                  final encoded =
                                      Uri.encodeComponent(item.apiId);
                                  context.push('/compose/$encoded/logs');
                                },
                                onQuickEdit: () => _handleQuickEdit(item),
                                onQuickDestroy: () => _quickDestroy(
                                  context,
                                  item,
                                  containers,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
      ),
    );
  }

  Future<void> _handleQuickEdit(ComposeItem item) async {
    if (_loadingEditApiId != null) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _loadingEditApiId = item.apiId);
    try {
      final detail = await api.getComposeDetail(id: item.apiId);
      if (!mounted) return;
      setState(() => _loadingEditApiId = null);
      final changed = await context.push<bool>(
        '/editor',
        extra: {'editDetail': detail},
      );
      if (changed == true) {
        ref.read(composeListProvider.notifier).refresh();
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingEditApiId = null);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('读取配置失败: $e')),
        );
      }
    }
  }

  Future<void> _showQuickCreateSheet(BuildContext context) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final screenWidth = MediaQuery.sizeOf(context).width;

    final action = await showGeneralDialog<String>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: '关闭新建菜单',
      barrierColor: Colors.black.withValues(alpha: isDark ? 0.36 : 0.16),
      transitionDuration: const Duration(milliseconds: 170),
      pageBuilder: (ctx, _, _) {
        return SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.only(
                top: kToolbarHeight + 4,
                right: 14,
                left: 14,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: math.min(264, screenWidth - 28),
                ),
                child: _FrostedCreateMenu(
                  isDark: isDark,
                  onSelected: (value) => Navigator.of(ctx).pop(value),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            alignment: Alignment.topRight,
            scale: Tween<double>(begin: 0.90, end: 1.0).animate(curved),
            child: child,
          ),
        );
      },
    );

    if (action == null || !context.mounted) return;

    if (action == 'clipboard') {
      await ref
          .read(clipboardBannerProvider.notifier)
          .checkClipboard(force: true);
      final candidate = ref.read(clipboardBannerProvider);
      if (!context.mounted) return;
      if (candidate == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('剪贴板里未检测到有效的 Compose YAML 或链接，已打开空白编辑器'),
          ),
        );
        final changed = await context.push<bool>('/editor');
        if (changed == true) {
          ref.read(composeListProvider.notifier).refresh();
        }
        return;
      }
      ref.read(clipboardBannerProvider.notifier).dismissCurrent();
      final changed = await context.push<bool>(
        '/editor',
        extra: {'clipboardCandidate': candidate},
      );
      if (changed == true) {
        ref.read(composeListProvider.notifier).refresh();
      }
      return;
    }

    if (action == 'remote') {
      final changed = await context.push<bool>(
        '/editor',
        extra: {'openRemoteImport': true},
      );
      if (changed == true) {
        ref.read(composeListProvider.notifier).refresh();
      }
      return;
    }

    final changed = await context.push<bool>('/editor');
    if (changed == true) {
      ref.read(composeListProvider.notifier).refresh();
    }
  }

  Future<void> _showServerSwitcher(BuildContext context) async {
    final session = ref.read(serverSessionProvider);
    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: '切换服务器',
      barrierColor: Colors.black.withValues(alpha: 0.42),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, _) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primaryText =
            isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
        final mutedText =
            isDark ? const Color(0xFF8B93A7) : const Color(0xFF64748B);
        final accent =
            isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
        final dangerColor =
            isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
        final glassBg = isDark
            ? const Color(0xFF151923).withValues(alpha: 0.88)
            : Colors.white.withValues(alpha: 0.90);
        final borderColor = isDark
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.black.withValues(alpha: 0.08);
        final itemBg = isDark
            ? const Color(0xFF0F131C).withValues(alpha: 0.72)
            : const Color(0xFFF4F6F9).withValues(alpha: 0.85);
        final activeItemBg = isDark
            ? const Color(0xFF17253D).withValues(alpha: 0.78)
            : const Color(0xFFEFF6FF).withValues(alpha: 0.95);

        return SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 460,
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
                ),
                child: Material(
                  color: Colors.transparent,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                      child: Container(
                        decoration: BoxDecoration(
                          color: glassBg,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: borderColor),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.52 : 0.16,
                              ),
                              blurRadius: 30,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                child: Container(
                                  width: 36,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: mutedText.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(
                                      Icons.dns_rounded,
                                      size: 19,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '切换 DPanel 服务器',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            color: primaryText,
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Text(
                                          '已保存 ${session.servers.length} 个服务器实例',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: mutedText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Material(
                                    color: accent.withValues(alpha: 0.13),
                                    borderRadius: BorderRadius.circular(10),
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () {
                                        Navigator.pop(ctx);
                                        context.push('/server/connect');
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.add_rounded,
                                              size: 15,
                                              color: accent,
                                            ),
                                            const SizedBox(width: 3),
                                            Text(
                                              '新增',
                                              style: TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: accent,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 20,
                                      color: mutedText,
                                    ),
                                    onPressed: () => Navigator.pop(ctx),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              for (var i = 0; i < session.servers.length; i++)
                                Builder(
                                  builder: (_) {
                                    final s = session.servers[i];
                                    final selected =
                                        s.id == session.activeServer?.id;
                                    return Padding(
                                      padding: EdgeInsets.only(
                                        bottom:
                                            i == session.servers.length - 1
                                                ? 0
                                                : 8,
                                      ),
                                      child: Material(
                                        color: selected ? activeItemBg : itemBg,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          side: BorderSide(
                                            color: selected
                                                ? accent.withValues(alpha: 0.48)
                                                : borderColor,
                                            width: selected ? 1.2 : 1,
                                          ),
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          onTap: () async {
                                            Navigator.pop(ctx);
                                            if (!selected) {
                                              try {
                                                await ref
                                                    .read(
                                                      serverSessionProvider
                                                          .notifier,
                                                    )
                                                    .selectServer(s.id);
                                                if (!context.mounted) return;
                                                ref.invalidate(
                                                  composeListProvider,
                                                );
                                                showSwitchNotice(
                                                  context,
                                                  '已切换到 ${s.name}',
                                                );
                                              } on DpanelApiException catch (e) {
                                                if (!context.mounted) return;
                                                if (e.requiresTwoFa) {
                                                  context.push(
                                                    '/server/connect',
                                                    extra: s,
                                                  );
                                                } else {
                                                  showSwitchNotice(
                                                    context,
                                                    '切换失败: ${e.message}',
                                                    error: true,
                                                  );
                                                }
                                              } catch (e) {
                                                if (!context.mounted) return;
                                                if (e
                                                    .toString()
                                                    .contains('未保存密码')) {
                                                  context.push(
                                                    '/server/connect',
                                                    extra: s,
                                                  );
                                                } else {
                                                  showSwitchNotice(
                                                    context,
                                                    '切换失败: $e',
                                                    error: true,
                                                  );
                                                }
                                              }
                                            }
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 13,
                                              vertical: 11,
                                            ),
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 9,
                                                  height: 9,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: selected
                                                        ? const Color(
                                                            0xFF10B981,
                                                          )
                                                        : mutedText.withValues(
                                                            alpha: 0.4,
                                                          ),
                                                  ),
                                                ),
                                                const SizedBox(width: 11),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Row(
                                                        children: [
                                                          Flexible(
                                                            child: Text(
                                                              s.name,
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 14.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w700,
                                                                color:
                                                                    primaryText,
                                                              ),
                                                            ),
                                                          ),
                                                          if (selected) ...[
                                                            const SizedBox(
                                                              width: 6,
                                                            ),
                                                            Container(
                                                              padding:
                                                                  const EdgeInsets
                                                                      .symmetric(
                                                                horizontal: 6,
                                                                vertical: 1.5,
                                                              ),
                                                              decoration:
                                                                  BoxDecoration(
                                                                color: accent
                                                                    .withValues(
                                                                  alpha: 0.16,
                                                                ),
                                                                borderRadius:
                                                                    BorderRadius
                                                                        .circular(
                                                                  6,
                                                                ),
                                                              ),
                                                              child: Text(
                                                                '当前',
                                                                style:
                                                                    TextStyle(
                                                                  fontSize:
                                                                      10.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                  color: accent,
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        s.normalizedBaseUrl,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontFamily:
                                                              'monospace',
                                                          color: mutedText,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Icon(
                                                  selected
                                                      ? Icons
                                                          .check_circle_rounded
                                                      : Icons
                                                          .chevron_right_rounded,
                                                  size: selected ? 19 : 18,
                                                  color: selected
                                                      ? accent
                                                      : mutedText.withValues(
                                                          alpha: 0.65,
                                                        ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              if (session.activeServer != null) ...[
                                const SizedBox(height: 12),
                                Material(
                                  color: dangerColor.withValues(
                                    alpha: isDark ? 0.13 : 0.08,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                    side: BorderSide(
                                      color: dangerColor.withValues(
                                        alpha: isDark ? 0.28 : 0.2,
                                      ),
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () async {
                                      Navigator.pop(ctx);
                                      await ref
                                          .read(serverSessionProvider.notifier)
                                          .logoutCurrentServer();
                                      if (context.mounted) {
                                        context.go('/server/connect');
                                      }
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 11,
                                      ),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.logout_rounded,
                                            size: 17,
                                            color: dangerColor,
                                          ),
                                          const SizedBox(width: 7),
                                          Flexible(
                                            child: Text(
                                              '退出当前服务器 (${session.activeServer!.name})',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 13.5,
                                                fontWeight: FontWeight.w600,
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
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
      transitionBuilder: (ctx, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );
  }

  Future<void> _showEnvSwitcher(BuildContext context) async {
    final session = ref.read(serverSessionProvider);
    await showGeneralDialog<void>(
      context: context,
      useRootNavigator: true,
      barrierDismissible: true,
      barrierLabel: '切换 Docker 环境',
      barrierColor: Colors.black.withValues(alpha: 0.42),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, _) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primaryText =
            isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
        final mutedText =
            isDark ? const Color(0xFF8B93A7) : const Color(0xFF64748B);
        final accent =
            isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
        final glassBg = isDark
            ? const Color(0xFF151923).withValues(alpha: 0.88)
            : Colors.white.withValues(alpha: 0.90);
        final borderColor = isDark
            ? Colors.white.withValues(alpha: 0.12)
            : Colors.black.withValues(alpha: 0.08);
        final itemBg = isDark
            ? const Color(0xFF0F131C).withValues(alpha: 0.72)
            : const Color(0xFFF4F6F9).withValues(alpha: 0.85);
        final activeItemBg = isDark
            ? const Color(0xFF17253D).withValues(alpha: 0.78)
            : const Color(0xFFEFF6FF).withValues(alpha: 0.95);

        return SafeArea(
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 16, 12, 14),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 460,
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.72,
                ),
                child: Material(
                  color: Colors.transparent,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(24),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                      child: Container(
                        decoration: BoxDecoration(
                          color: glassBg,
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: borderColor),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.52 : 0.16,
                              ),
                              blurRadius: 30,
                              offset: const Offset(0, 14),
                            ),
                          ],
                        ),
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Center(
                                child: Container(
                                  width: 36,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: mutedText.withValues(alpha: 0.35),
                                    borderRadius: BorderRadius.circular(99),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: accent.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(
                                      Icons.hub_outlined,
                                      size: 19,
                                      color: accent,
                                    ),
                                  ),
                                  const SizedBox(width: 11),
                                  Expanded(
                                    child: Text(
                                      '切换 Docker 宿主机环境',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: primaryText,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    icon: Icon(
                                      Icons.close_rounded,
                                      size: 20,
                                      color: mutedText,
                                    ),
                                    onPressed: () => Navigator.pop(ctx),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              for (var i = 0; i < session.envs.length; i++)
                                Builder(
                                  builder: (_) {
                                    final env = session.envs[i];
                                    final selected =
                                        env.name == session.currentEnvName;
                                    return Padding(
                                      padding: EdgeInsets.only(
                                        bottom: i == session.envs.length - 1
                                            ? 0
                                            : 8,
                                      ),
                                      child: Material(
                                        color: selected ? activeItemBg : itemBg,
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          side: BorderSide(
                                            color: selected
                                                ? accent.withValues(alpha: 0.48)
                                                : borderColor,
                                            width: selected ? 1.2 : 1,
                                          ),
                                        ),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          onTap: () async {
                                            Navigator.pop(ctx);
                                            if (!selected) {
                                              try {
                                                await ref
                                                    .read(
                                                      serverSessionProvider
                                                          .notifier,
                                                    )
                                                    .switchEnv(env.name);
                                                if (!context.mounted) return;
                                                ref.invalidate(
                                                  composeListProvider,
                                                );
                                                showSwitchNotice(
                                                  context,
                                                  '已切换到 ${env.displayName}',
                                                );
                                              } catch (e) {
                                                if (context.mounted) {
                                                  showSwitchNotice(
                                                    context,
                                                    '切换环境失败: $e',
                                                    error: true,
                                                  );
                                                }
                                              }
                                            }
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 13,
                                              vertical: 11,
                                            ),
                                            child: Row(
                                              children: [
                                                Container(
                                                  width: 9,
                                                  height: 9,
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: env.available
                                                        ? const Color(
                                                            0xFF10B981,
                                                          )
                                                        : const Color(
                                                            0xFFEF4444,
                                                          ),
                                                  ),
                                                ),
                                                const SizedBox(width: 11),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        env.displayName,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 14.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: primaryText,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 2),
                                                      Text(
                                                        env.address.isNotEmpty
                                                            ? env.address
                                                            : env.name,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontFamily:
                                                              'monospace',
                                                          color: mutedText,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                if (selected)
                                                  Icon(
                                                    Icons.check_circle_rounded,
                                                    size: 19,
                                                    color: accent,
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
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
          ),
        );
      },
      transitionBuilder: (ctx, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.08),
              end: Offset.zero,
            ).animate(curved),
            child: ScaleTransition(
              scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
              child: child,
            ),
          ),
        );
      },
    );
  }

  Future<void> _quickDeploy(BuildContext context, ComposeItem item) async {
    final opts = await showDeployOptionsSheet(context);
    if (opts == null || !context.mounted) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;

    await showComposeProgressSheet(
      context,
      composeApiId: item.apiId,
      title: '部署 ${item.name}',
      task: (log) async {
        await api.syncComposeDir(id: item.apiId);
        if (opts.panelPullImage) {
          await api.pullComposeImagesViaPanel(
            id: item.apiId,
            envItems: item.setting.environment,
            deployServiceNames: opts.deployServiceNames,
            onLog: log,
          );
        }
        await api.deployCompose(
          id: item.apiId,
          environment: item.setting.environment,
          createPath: opts.createPath,
          removeOrphans: opts.removeOrphans,
          pullImage: opts.pullImage,
          build: opts.build,
        );
      },
    );
    ref.read(composeListProvider.notifier).refresh();
  }

  Future<void> _quickCtrl(
    BuildContext context,
    ComposeItem item,
    List<ComposeContainerItem> containers,
    String op,
    String label,
  ) async {
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    await showComposeProgressSheet(
      context,
      composeApiId: item.apiId,
      title: '$label · ${item.name}',
      requireWs: false,
      task: (log) => api.ctrlComposeReliable(
        id: item.apiId,
        op: op,
        containers: containers,
        onLog: log,
      ),
    );
    ref.read(composeListProvider.notifier).refresh();
  }

  Future<void> _quickDestroy(
    BuildContext context,
    ComposeItem item,
    List<ComposeContainerItem> containers,
  ) async {
    final opts = await showDestroyConfirmDialog(
      context,
      item: item,
      containerCount: containers.length,
    );
    if (opts == null || !context.mounted) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;

    await showComposeProgressSheet(
      context,
      composeApiId: item.apiId,
      title: '销毁 ${item.name}',
      requireWs: false,
      task: (log) => api.destroyComposeReliable(
        id: item.apiId,
        containers: containers,
        deleteContainer: opts['deleteContainer'] ?? true,
        deleteImage: opts['deleteImage'] ?? false,
        deleteVolume: opts['deleteVolume'] ?? false,
        deleteData: opts['deleteData'] ?? false,
        deletePath: opts['deletePath'] ?? false,
        onLog: log,
      ),
    );
    ref.read(composeListProvider.notifier).refresh();
  }
}

class _TopSwitcherPill extends StatelessWidget {
  const _TopSwitcherPill({
    required this.label,
    required this.backgroundColor,
    required this.borderColor,
    required this.textColor,
    required this.onTap,
    this.dotColor,
    this.icon,
  });

  final String label;
  final Color backgroundColor;
  final Color borderColor;
  final Color textColor;
  final VoidCallback? onTap;
  final Color? dotColor;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ] else if (icon != null) ...[
                Icon(icon, size: 14, color: textColor.withValues(alpha: 0.7)),
                const SizedBox(width: 5),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: textColor,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: textColor.withValues(alpha: 0.55),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeaderIconBtn extends StatelessWidget {
  const _HeaderIconBtn({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: 21, color: color.withValues(alpha: 0.85)),
    );
  }
}

class _StatusFilterPill extends StatelessWidget {
  const _StatusFilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = SongPorcelainTheme.compose(isDark);
    final selectedBg = palette.accent;
    final selectedFg = palette.onAccent;
    final normalBg = palette.cardBg;
    final normalBorder = palette.border;
    final normalFg = palette.mutedText;

    return Material(
      color: selected ? selectedBg : normalBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? Colors.transparent : normalBorder,
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 30,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (dotColor != null) ...[
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                      color: selected ? selectedFg : normalFg,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    '$count',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w600,
                      color: selected
                          ? selectedFg.withValues(alpha: 0.72)
                          : normalFg.withValues(alpha: 0.55),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ClipboardImportBanner extends StatelessWidget {
  const _ClipboardImportBanner({
    required this.candidate,
    required this.onDismiss,
    required this.onImport,
  });

  final ClipboardComposeCandidate candidate;
  final VoidCallback onDismiss;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = SongPorcelainTheme.compose(isDark);
    final bg = palette.accentSoftBg;
    final border = palette.accent.withValues(alpha: isDark ? 0.35 : 0.25);
    final accent = palette.accent;
    final textPrimary = palette.primaryText;
    final textSecondary = palette.mutedText;

    final title = switch (candidate.kind) {
      ClipboardComposeKind.yaml => '检测到剪贴板 Compose YAML',
      ClipboardComposeKind.remoteUrl => '检测到 Compose YAML 链接',
      ClipboardComposeKind.gitUrl => '检测到 Git 仓库链接',
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 11, 12, 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.content_paste_go_rounded,
                size: 17,
                color: accent,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            candidate.subtitle,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: textSecondary),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 6,
            children: [
              TextButton(
                onPressed: onDismiss,
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: textSecondary,
                ),
                child: const Text('忽略'),
              ),
              FilledButton(
                onPressed: onImport,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: accent,
                ),
                child: const Text('一键导入'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CardVisualPalette {
  const _CardVisualPalette({
    required this.accent,
    required this.iconBg,
    required this.cardBg,
    required this.borderColor,
    required this.badgeBg,
    required this.badgeFg,
    required this.statusLabel,
  });

  final Color accent;
  final Color iconBg;
  final Color cardBg;
  final Color borderColor;
  final Color badgeBg;
  final Color badgeFg;
  final String statusLabel;

  static _CardVisualPalette resolve(ComposeSetting setting, bool isDark) {
    final compose = SongPorcelainTheme.compose(isDark);
    return switch (setting.visualState) {
      ComposeVisualState.running => _CardVisualPalette(
          accent: isDark ? const Color(0xFF34D399) : const Color(0xFF0F9D68),
          iconBg: isDark
              ? const Color(0xFF10B981).withValues(alpha: 0.18)
              : const Color(0xFFE3F7EE),
          cardBg: compose.cardBg,
          borderColor:
              isDark ? const Color(0xFF1F3B31) : const Color(0xFFCBEBD9),
          badgeBg: isDark
              ? const Color(0xFF10B981).withValues(alpha: 0.18)
              : const Color(0xFFE3F7EE),
          badgeFg: isDark ? const Color(0xFF34D399) : const Color(0xFF0C8558),
          statusLabel: '运行中',
        ),
      ComposeVisualState.deploying => _CardVisualPalette(
          accent: compose.accent,
          iconBg: compose.accentSoftBg,
          cardBg: compose.cardBg,
          borderColor:
              isDark ? const Color(0xFF263854) : const Color(0xFFD2E0F0),
          badgeBg: compose.accentSoftBg,
          badgeFg: compose.accent,
          statusLabel: '部署中',
        ),
      ComposeVisualState.stopped => _CardVisualPalette(
          accent: isDark ? const Color(0xFFE4B363) : const Color(0xFFC97A1D),
          iconBg: isDark
              ? const Color(0xFFD49B4B).withValues(alpha: 0.18)
              : const Color(0xFFFBF2E1),
          cardBg: compose.cardBg,
          borderColor:
              isDark ? const Color(0xFF362C1E) : const Color(0xFFEEDFC4),
          badgeBg: isDark
              ? const Color(0xFFD49B4B).withValues(alpha: 0.18)
              : const Color(0xFFFBF2E1),
          badgeFg: isDark ? const Color(0xFFE4B363) : const Color(0xFFA86314),
          statusLabel: '已停止',
        ),
      ComposeVisualState.waiting => _CardVisualPalette(
          accent: isDark ? const Color(0xFF94908A) : const Color(0xFF8A8780),
          iconBg: isDark ? const Color(0xFF222328) : const Color(0xFFEFEEEB),
          cardBg: isDark ? const Color(0xFF12141A) : const Color(0xFFF9F8F6),
          borderColor:
              isDark ? const Color(0xFF25272F) : const Color(0xFFE5E3DD),
          badgeBg: isDark ? const Color(0xFF222328) : const Color(0xFFEFEEEB),
          badgeFg: isDark ? const Color(0xFF9C9891) : const Color(0xFF75726B),
          statusLabel: '未部署',
        ),
      ComposeVisualState.error => _CardVisualPalette(
          accent: isDark ? const Color(0xFFF07B72) : const Color(0xFFC23B2B),
          iconBg: isDark
              ? const Color(0xFFC23B2B).withValues(alpha: 0.20)
              : const Color(0xFFFDECEC),
          cardBg: isDark ? const Color(0xFF1A1416) : const Color(0xFFFFFFFF),
          borderColor:
              isDark ? const Color(0xFF472426) : const Color(0xFFF3D5D2),
          badgeBg: isDark
              ? const Color(0xFFC23B2B).withValues(alpha: 0.20)
              : const Color(0xFFFDECEC),
          badgeFg: isDark ? const Color(0xFFF07B72) : const Color(0xFFC23B2B),
          statusLabel: '异常',
        ),
    };
  }
}

class _ComposeCard extends StatelessWidget {
  const _ComposeCard({
    required this.item,
    required this.containers,
    required this.loadingEdit,
    required this.onOpenDetail,
    required this.onQuickDeploy,
    required this.onQuickCtrl,
    required this.onOpenLogs,
    required this.onQuickEdit,
    required this.onQuickDestroy,
  });

  final ComposeItem item;
  final List<ComposeContainerItem> containers;
  final bool loadingEdit;
  final VoidCallback onOpenDetail;
  final VoidCallback onQuickDeploy;
  final void Function(String op, String label) onQuickCtrl;
  final VoidCallback onOpenLogs;
  final VoidCallback onQuickEdit;
  final VoidCallback onQuickDestroy;

  String _resolveSubtitle() {
    if (item.title.isNotEmpty) return item.title;
    if (containers.isNotEmpty) {
      final names = containers
          .map((c) => c.cleanName.isNotEmpty ? c.cleanName : c.service)
          .where((e) => e.isNotEmpty)
          .toList();
      if (names.isNotEmpty) {
        return names.length == 1 ? names.first : names.take(2).join(' · ');
      }
    }
    if (item.setting.updatedAt.isNotEmpty) return item.setting.updatedAt;
    return 'docker-compose';
  }

  String _resolveSourceTag() {
    return switch (item.setting.type) {
      'outPath' => '外部项目',
      'storagePath' => '目录同步',
      'store' => '应用商店',
      'remoteUrl' => '远程配置',
      _ => '面板托管',
    };
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final setting = item.setting;
    final palette = _CardVisualPalette.resolve(setting, isDark);

    final primaryText =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final mutedText =
        isDark ? const Color(0xFF8B94A8) : const Color(0xFF8690A2);
    final dividerColor =
        isDark ? const Color(0xFF222838) : const Color(0xFFEDF0F5);
    final pillBtnBg =
        isDark ? const Color(0xFF1E2432) : const Color(0xFFF3F5F8);
    final pillBtnFg =
        isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155);
    final dangerColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFE53935);

    final portLabels = <String>{};
    for (final c in containers) {
      for (final p in c.publishers) {
        if (p.publishedPort > 0) {
          portLabels.add(
            p.targetPort > 0
                ? '${p.publishedPort}:${p.targetPort}'
                : ':${p.publishedPort}',
          );
        }
      }
    }

    final composeTheme = SongPorcelainTheme.compose(isDark);
    final bluePillBg = composeTheme.accentSoftBg;
    final bluePillFg = composeTheme.accent;
    final greyPillBg =
        isDark ? const Color(0xFF1F2534) : const Color(0xFFF1F3F7);
    final greyPillFg =
        isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
    final indigoPillBg =
        isDark ? const Color(0xFF232042) : const Color(0xFFEEEFFF);
    final indigoPillFg =
        isDark ? const Color(0xFFA5B4FC) : const Color(0xFF4F46E5);

    final containerBadge = containers.isNotEmpty
        ? '${containers.length} 容器'
        : (setting.updatedAt.isNotEmpty
            ? setting.updatedAt.split(' ').first
            : '');

    return DecoratedBox(
      decoration: BoxDecoration(
        color: palette.cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: palette.borderColor, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.22 : 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpenDetail,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header: 40x40 cube icon + name/subtitle + pill status badge
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: palette.iconBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.view_in_ar_rounded,
                        size: 20,
                        color: palette.accent,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                              color: primaryText,
                            ),
                          ),
                          const SizedBox(height: 1.5),
                          Text(
                            _resolveSubtitle(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontFamily: 'monospace',
                              color: mutedText,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 96),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color: palette.badgeBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: palette.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                palette.statusLabel,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: palette.badgeFg,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Middle tag pills: strictly single horizontal line (no wrapping)
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final port in portLabels.take(3)) ...[
                        _CardTagPill(
                          label: port,
                          bg: bluePillBg,
                          fg: bluePillFg,
                          mono: true,
                        ),
                        const SizedBox(width: 6),
                      ],
                      if (containerBadge.isNotEmpty) ...[
                        _CardTagPill(
                          label: containerBadge,
                          bg: greyPillBg,
                          fg: greyPillFg,
                          mono: true,
                        ),
                        const SizedBox(width: 6),
                      ],
                      _CardTagPill(
                        label: _resolveSourceTag(),
                        bg: indigoPillBg,
                        fg: indigoPillFg,
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),
                Divider(height: 1, thickness: 0.8, color: dividerColor),
                const SizedBox(height: 10),

                // Bottom 4 equal-width compact rounded pill action buttons
                Row(
                  children: setting.isWaiting
                      ? [
                          Expanded(
                            child: _CardPillAction(
                              icon: Icons.rocket_launch_rounded,
                              label: '部署',
                              bg: pillBtnBg,
                              fg: bluePillFg,
                              onTap: onQuickDeploy,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _CardPillAction(
                              icon: Icons.edit_outlined,
                              label: '编辑',
                              bg: pillBtnBg,
                              fg: pillBtnFg,
                              loading: loadingEdit,
                              onTap: loadingEdit ? null : onQuickEdit,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _CardPillAction(
                              icon: Icons.terminal_rounded,
                              label: '日志',
                              bg: pillBtnBg,
                              fg: pillBtnFg,
                              onTap: onOpenLogs,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _CardPillAction(
                              icon: Icons.delete_outline_rounded,
                              label: '销毁',
                              bg: pillBtnBg,
                              fg: dangerColor,
                              onTap: onQuickDestroy,
                            ),
                          ),
                        ]
                      : [
                          Expanded(
                            child: _CardPillAction(
                              icon: setting.isRunning
                                  ? Icons.crop_square_rounded
                                  : Icons.play_arrow_rounded,
                              label: setting.isRunning ? '停止' : '启动',
                              bg: pillBtnBg,
                              fg: setting.isRunning
                                  ? pillBtnFg
                                  : const Color(0xFF059669),
                              iconColor: setting.isRunning
                                  ? pillBtnFg
                                  : const Color(0xFF10B981),
                              onTap: () => setting.isRunning
                                  ? onQuickCtrl('stop', '停止')
                                  : onQuickCtrl('start', '启动'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _CardPillAction(
                              icon: Icons.refresh_rounded,
                              label: '重启',
                              bg: pillBtnBg,
                              fg: pillBtnFg,
                              onTap: () => onQuickCtrl('restart', '重启'),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _CardPillAction(
                              icon: Icons.terminal_rounded,
                              label: '日志',
                              bg: pillBtnBg,
                              fg: pillBtnFg,
                              onTap: onOpenLogs,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _CardPillAction(
                              icon: Icons.delete_outline_rounded,
                              label: '销毁',
                              bg: pillBtnBg,
                              fg: dangerColor,
                              onTap: onQuickDestroy,
                            ),
                          ),
                        ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CardTagPill extends StatelessWidget {
  const _CardTagPill({
    required this.label,
    required this.bg,
    required this.fg,
    this.mono = false,
  });

  final String label;
  final Color bg;
  final Color fg;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          fontFamily: mono ? 'monospace' : null,
          color: fg,
        ),
      ),
    );
  }
}

class _CardPillAction extends StatelessWidget {
  const _CardPillAction({
    required this.icon,
    required this.label,
    required this.bg,
    required this.fg,
    required this.onTap,
    this.iconColor,
    this.loading = false,
  });

  final IconData icon;
  final String label;
  final Color bg;
  final Color fg;
  final Color? iconColor;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final effectiveIconColor = iconColor ?? fg;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 34,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (loading)
                    SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.6,
                        color: effectiveIconColor,
                      ),
                    )
                  else
                    Icon(icon, size: 13.5, color: effectiveIconColor),
                  const SizedBox(width: 3.5),
                  Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FrostedCreateMenu extends StatelessWidget {
  const _FrostedCreateMenu({
    required this.isDark,
    required this.onSelected,
  });

  final bool isDark;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final glassSurface = isDark
        ? const Color(0xFF171C28).withValues(alpha: 0.82)
        : Colors.white.withValues(alpha: 0.84);
    final glassBorder = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.88);
    final dividerColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.06);
    final primaryText =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final mutedText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.14),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            decoration: BoxDecoration(
              color: glassSurface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: glassBorder, width: 1),
            ),
            child: Material(
              color: Colors.transparent,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _FrostedMenuItem(
                    icon: Icons.content_paste_go_rounded,
                    iconBg: isDark
                        ? const Color(0xFF3B82F6).withValues(alpha: 0.2)
                        : const Color(0xFFEFF6FF),
                    iconColor: isDark
                        ? const Color(0xFF60A5FA)
                        : const Color(0xFF2563EB),
                    title: '从剪贴板导入',
                    subtitle: '自动识别 YAML 或仓库链接',
                    titleColor: primaryText,
                    subtitleColor: mutedText,
                    onTap: () => onSelected('clipboard'),
                  ),
                  Divider(height: 1, thickness: 1, color: dividerColor, indent: 56),
                  _FrostedMenuItem(
                    icon: Icons.code_rounded,
                    iconBg: isDark
                        ? Colors.white.withValues(alpha: 0.1)
                        : const Color(0xFFF1F5F9),
                    iconColor: primaryText,
                    title: '空白编辑器',
                    subtitle: 'YAML 高亮与 .env 表单',
                    titleColor: primaryText,
                    subtitleColor: mutedText,
                    onTap: () => onSelected('blank'),
                  ),
                  Divider(height: 1, thickness: 1, color: dividerColor, indent: 56),
                  _FrostedMenuItem(
                    icon: Icons.link_rounded,
                    iconBg: isDark
                        ? const Color(0xFF10B981).withValues(alpha: 0.2)
                        : const Color(0xFFECFDF5),
                    iconColor: isDark
                        ? const Color(0xFF34D399)
                        : const Color(0xFF059669),
                    title: 'URL / Git 导入',
                    subtitle: '拉取远程 Compose 文件',
                    titleColor: primaryText,
                    subtitleColor: mutedText,
                    onTap: () => onSelected('remote'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FrostedMenuItem extends StatelessWidget {
  const _FrostedMenuItem({
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.titleColor,
    required this.subtitleColor,
    required this.onTap,
  });

  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String title;
  final String subtitle;
  final Color titleColor;
  final Color subtitleColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, size: 18, color: iconColor),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: titleColor,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: subtitleColor,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
