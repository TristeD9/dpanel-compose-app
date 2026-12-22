import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/container_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import 'container_providers.dart';

enum _ContainerFilter { all, running, stopped, compose, standalone }

class ContainerListTab extends ConsumerStatefulWidget {
  const ContainerListTab({super.key});

  @override
  ConsumerState<ContainerListTab> createState() => _ContainerListTabState();
}

class _ContainerListTabState extends ConsumerState<ContainerListTab> {
  final _searchCtrl = TextEditingController();
  bool _searching = false;
  _ContainerFilter _filter = _ContainerFilter.all;
  String? _busyContainerId;
  bool _pruning = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int _stateSortOrder(DockerContainerItem item) {
    return switch (item.visualState) {
      ContainerVisualState.running => 0,
      ContainerVisualState.paused => 1,
      ContainerVisualState.error => 2,
      ContainerVisualState.stopped => 3,
    };
  }

  List<DockerContainerItem> _applyFilters(List<DockerContainerItem> items) {
    final q = _searchCtrl.text.trim().toLowerCase();
    final filtered = items.where((item) {
      final matchesFilter = switch (_filter) {
        _ContainerFilter.all => true,
        _ContainerFilter.running => item.isRunning,
        _ContainerFilter.stopped => !item.isRunning,
        _ContainerFilter.compose => item.isComposeManaged,
        _ContainerFilter.standalone => !item.isComposeManaged,
      };
      if (!matchesFilter) return false;
      if (q.isEmpty) return true;
      return item.cleanName.toLowerCase().contains(q) ||
          item.image.toLowerCase().contains(q) ||
          item.shortId.toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) {
      final byState = _stateSortOrder(a).compareTo(_stateSortOrder(b));
      if (byState != 0) return byState;
      return a.cleanName.toLowerCase().compareTo(b.cleanName.toLowerCase());
    });
    return filtered;
  }

  Future<void> _runStatusOp(
    DockerContainerItem item,
    String operate,
    String label,
  ) async {
    if (_busyContainerId != null) return;
    if (item.isDpanelSelf && (operate == 'stop' || operate == 'pause')) {
      final ok = await _confirmDpanelSelfDanger(
        actionLabel: label,
        containerName: item.cleanName,
      );
      if (!ok || !mounted) return;
    }

    final api = ref.read(activeApiClientProvider);
    if (api == null) return;

    setState(() => _busyContainerId = item.id);
    try {
      await api.containerStatus(md5: item.cleanName, operate: operate);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${item.cleanName} 已执行$label'),
          duration: const Duration(milliseconds: 1400),
        ),
      );
      await ref.read(containerListProvider.notifier).refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$label失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busyContainerId = null);
    }
  }

  Future<void> _handleDelete(DockerContainerItem item) async {
    final opts = await showDeleteContainerDialog(
      context,
      containerName: item.cleanName,
      isDpanelSelf: item.isDpanelSelf,
    );
    if (opts == null || !mounted) return;

    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _busyContainerId = item.id);
    try {
      await api.containerDelete(
        md5: item.cleanName,
        deleteImage: opts['deleteImage'] ?? false,
        deleteVolume: opts['deleteVolume'] ?? false,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除容器 ${item.cleanName}')),
      );
      await ref.read(containerListProvider.notifier).refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busyContainerId = null);
    }
  }

  Future<void> _handlePrune(int stoppedCount) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '清理已停止容器？',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: Text(
          stoppedCount > 0
              ? '将移除所有处于停止状态的容器（当前检测到 $stoppedCount 个），运行中的容器不受影响。'
              : '将扫描并清理宿主机上所有已停止容器，运行中的容器不受影响。',
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认清理'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _pruning = true);
    try {
      await api.pruneContainers();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已停止容器清理完成')),
      );
      await ref.read(containerListProvider.notifier).refresh();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('清理失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _pruning = false);
    }
  }

  Future<bool> _confirmDpanelSelfDanger({
    required String actionLabel,
    required String containerName,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '高危操作：面板自身容器',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: Text(
          '容器 $containerName 是 DPanel 面板自身。$actionLabel后将立即断开与服务器的连接，需要登录宿主机手动恢复。确定继续吗？',
          style: const TextStyle(fontSize: 13.5, height: 1.48),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('仍要$actionLabel'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = SongPorcelainTheme.container(isDark);
    final canvasBg = palette.canvasBg;
    final cardBg = palette.cardBg;
    final borderColor = palette.border;
    final primaryText = palette.primaryText;
    final mutedText = palette.mutedText;
    final dangerColor =
        isDark ? const Color(0xFFF07B72) : const Color(0xFFC23B2B);

    final containerAsync = ref.watch(containerListProvider);
    final allItems = containerAsync.asData?.value ?? const <DockerContainerItem>[];
    final filtered = _applyFilters(allItems);

    final runningCount = allItems.where((e) => e.isRunning).length;
    final stoppedCount = allItems.where((e) => !e.isRunning).length;
    final composeCount = allItems.where((e) => e.isComposeManaged).length;
    final standaloneCount = allItems.length - composeCount;

    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final listBottomPad = bottomSafe + LiquidGlassTabBar.barHeight + 28;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    // Keep 2-column grid tiles tall enough at high text scale (e.g. 1.3x) for 0 overflow.
    final tileHeight = (158.0 * textScale.clamp(1.0, 1.35)).ceilToDouble();

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: canvasBg,
        surfaceTintColor: Colors.transparent,
        title: _searching
            ? Container(
                height: 36,
                padding: const EdgeInsets.symmetric(horizontal: 11),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: borderColor),
                ),
                alignment: Alignment.center,
                child: TextField(
                  controller: _searchCtrl,
                  autofocus: true,
                  style: TextStyle(fontSize: 13.5, color: primaryText),
                  decoration: InputDecoration(
                    hintText: '搜索容器名、镜像或 ID...',
                    hintStyle: TextStyle(fontSize: 13, color: mutedText),
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              )
            : Text(
                '容器',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: primaryText,
                ),
              ),
        actions: [
          IconButton(
            tooltip: _searching ? '关闭搜索' : '搜索容器',
            icon: Icon(
              _searching ? Icons.close_rounded : Icons.search_rounded,
              size: 20,
              color: primaryText,
            ),
            onPressed: () {
              setState(() {
                _searching = !_searching;
                if (!_searching) _searchCtrl.clear();
              });
            },
          ),
          IconButton(
            tooltip: '清理已停止容器',
            icon: Icon(
              Icons.cleaning_services_outlined,
              size: 19,
              color: primaryText,
            ),
            onPressed: _pruning ? null : () => _handlePrune(stoppedCount),
          ),
          IconButton(
            tooltip: '刷新',
            icon: Icon(Icons.refresh_rounded, size: 20, color: primaryText),
            onPressed: () => ref.read(containerListProvider.notifier).refresh(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(containerListProvider.notifier).refresh(),
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (_pruning)
              const SliverToBoxAdapter(
                child: LinearProgressIndicator(minHeight: 2),
              ),
            // Filter Pills Row with embedded counts
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final entry in [
                        (_ContainerFilter.all, '全部', allItems.length, null),
                        (
                          _ContainerFilter.running,
                          '运行中',
                          runningCount,
                          palette.accent,
                        ),
                        (
                          _ContainerFilter.stopped,
                          '已停止',
                          stoppedCount,
                          isDark
                              ? const Color(0xFFE4B363)
                              : const Color(0xFFC07A28),
                        ),
                        (
                          _ContainerFilter.compose,
                          'Compose',
                          composeCount,
                          null,
                        ),
                        (
                          _ContainerFilter.standalone,
                          '独立',
                          standaloneCount,
                          null,
                        ),
                      ]) ...[
                        if (entry.$1 != _ContainerFilter.all)
                          const SizedBox(width: 6),
                        _GridFilterPill(
                          label: entry.$2,
                          count: entry.$3,
                          dotColor: entry.$4,
                          selected: _filter == entry.$1,
                          palette: palette,
                          onTap: () => setState(() => _filter = entry.$1),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),

            // Body States
            containerAsync.when(
              loading: () => const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) => SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 36,
                          color: dangerColor,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '加载容器列表失败',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          err.toString(),
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: mutedText),
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () => ref.invalidate(containerListProvider),
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('重试'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              data: (_) {
                if (filtered.isEmpty) {
                  return SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.view_in_ar_outlined,
                              size: 40,
                              color: mutedText.withValues(alpha: 0.6),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              allItems.isEmpty ? '暂无容器' : '没有符合筛选条件的容器',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                                color: primaryText,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              allItems.isEmpty
                                  ? '前往 Compose 页面部署项目后将在此显示'
                                  : '可尝试清空搜索词或切换状态筛选',
                              style: TextStyle(fontSize: 12.5, color: mutedText),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(14, 2, 14, listBottomPad),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 2,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      mainAxisExtent: tileHeight,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final item = filtered[index];
                        return RepaintBoundary(
                          child: _ContainerGridTile(
                            item: item,
                            isDark: isDark,
                            busy: _busyContainerId == item.id,
                            onOpenDetail: () => context.push(
                              '/container/${Uri.encodeComponent(item.id)}',
                              extra: item,
                            ),
                            onTogglePower: () {
                              if (item.isRunning) {
                                _runStatusOp(item, 'stop', '停止');
                              } else if (item.isPaused) {
                                _runStatusOp(item, 'unpause', '恢复');
                              } else {
                                _runStatusOp(item, 'start', '启动');
                              }
                            },
                            onOpenLogs: () => context.push(
                              '/container/${Uri.encodeComponent(item.id)}/logs',
                              extra: item.cleanName,
                            ),
                            onMenuAction: (action) {
                              switch (action) {
                                case 'terminal':
                                  context.push(
                                    '/container/${Uri.encodeComponent(item.id)}/terminal',
                                    extra: item.cleanName,
                                  );
                                case 'start':
                                  _runStatusOp(item, 'start', '启动');
                                case 'stop':
                                  _runStatusOp(item, 'stop', '停止');
                                case 'restart':
                                  _runStatusOp(item, 'restart', '重启');
                                case 'pause':
                                  _runStatusOp(item, 'pause', '暂停');
                                case 'unpause':
                                  _runStatusOp(item, 'unpause', '恢复');
                                case 'copy_id':
                                  Clipboard.setData(
                                    ClipboardData(text: item.shortId),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('已复制容器 ID: ${item.shortId}'),
                                      duration:
                                          const Duration(milliseconds: 1200),
                                    ),
                                  );
                                case 'delete':
                                  _handleDelete(item);
                              }
                            },
                          ),
                        );
                      },
                      childCount: filtered.length,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _GridFilterPill extends StatelessWidget {
  const _GridFilterPill({
    required this.label,
    required this.count,
    required this.selected,
    required this.palette,
    required this.onTap,
    this.dotColor,
  });

  final String label;
  final int count;
  final bool selected;
  final TabPalette palette;
  final VoidCallback onTap;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? palette.accent : palette.cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: selected ? Colors.transparent : palette.border,
          width: 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5.5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null && !selected) ...[
                Container(
                  width: 5.5,
                  height: 5.5,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4.5),
              ],
              Text(
                '$label $count',
                maxLines: 1,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: selected ? palette.onAccent : palette.mutedText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContainerGridTile extends StatelessWidget {
  const _ContainerGridTile({
    required this.item,
    required this.isDark,
    required this.busy,
    required this.onOpenDetail,
    required this.onTogglePower,
    required this.onOpenLogs,
    required this.onMenuAction,
  });

  final DockerContainerItem item;
  final bool isDark;
  final bool busy;
  final VoidCallback onOpenDetail;
  final VoidCallback onTogglePower;
  final VoidCallback onOpenLogs;
  final ValueChanged<String> onMenuAction;

  @override
  Widget build(BuildContext context) {
    final palette = SongPorcelainTheme.container(isDark);
    final primaryText = palette.primaryText;
    final mutedText = palette.mutedText;
    final dividerColor =
        isDark ? const Color(0xFF1E2D29) : const Color(0xFFECF2EE);

    final (accent, chipBg, chipFg, cardBg, borderColor) =
        switch (item.visualState) {
      ContainerVisualState.running => (
          palette.accent,
          palette.accentSoftBg,
          palette.accent,
          palette.cardBg,
          palette.border,
        ),
      ContainerVisualState.paused => (
          isDark ? const Color(0xFF7CA4DE) : const Color(0xFF2B4C7E),
          isDark
              ? const Color(0xFF2B4C7E).withValues(alpha: 0.24)
              : const Color(0xFFE9EFF7),
          isDark ? const Color(0xFF7CA4DE) : const Color(0xFF2B4C7E),
          palette.cardBg,
          isDark ? const Color(0xFF24344B) : const Color(0xFFDCE5F2),
        ),
      ContainerVisualState.error => (
          isDark ? const Color(0xFFF07B72) : const Color(0xFFC23B2B),
          isDark
              ? const Color(0xFFC23B2B).withValues(alpha: 0.20)
              : const Color(0xFFFDECEC),
          isDark ? const Color(0xFFF07B72) : const Color(0xFFC23B2B),
          isDark ? const Color(0xFF1C1414) : const Color(0xFFFFFFFF),
          isDark ? const Color(0xFF472524) : const Color(0xFFF3D5D2),
        ),
      ContainerVisualState.stopped => (
          isDark ? const Color(0xFFE4B363) : const Color(0xFFC07A28),
          isDark
              ? const Color(0xFFD49B4B).withValues(alpha: 0.18)
              : const Color(0xFFFBF3E4),
          isDark ? const Color(0xFFE4B363) : const Color(0xFFA6661E),
          isDark ? const Color(0xFF141817) : const Color(0xFFFCFDFA),
          isDark ? const Color(0xFF332D22) : const Color(0xFFEBE4D7),
        ),
    };

    final portBg = palette.accentSoftBg;
    final portFg = palette.accent;
    final srcBg = item.isComposeManaged || item.isDpanelSelf
        ? (isDark ? const Color(0xFF1B283C) : const Color(0xFFE9EFF7))
        : (isDark ? const Color(0xFF1B2624) : const Color(0xFFEDF3F0));
    final srcFg = item.isComposeManaged || item.isDpanelSelf
        ? (isDark ? const Color(0xFF8FB4E8) : const Color(0xFF2B4C7E))
        : mutedText;

    final pwrBg = item.isRunning
        ? chipBg
        : (isDark ? const Color(0xFF1D2825) : const Color(0xFFEEF3F0));
    final pwrFg = item.isRunning ? accent : primaryText.withValues(alpha: 0.8);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: borderColor, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.035),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(17),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpenDetail,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(11, 10, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top: status pill + one-tap power button
                Row(
                  children: [
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: chipBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 5.5,
                              height: 5.5,
                              decoration: BoxDecoration(
                                color: accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                item.stateLabel,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: chipFg,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Material(
                      color: pwrBg,
                      borderRadius: BorderRadius.circular(9),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: busy ? null : onTogglePower,
                        child: SizedBox(
                          width: 28,
                          height: 28,
                          child: Center(
                            child: busy
                                ? SizedBox(
                                    width: 13,
                                    height: 13,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 1.8,
                                      color: pwrFg,
                                    ),
                                  )
                                : Icon(
                                    item.isRunning
                                        ? Icons.power_settings_new_rounded
                                        : Icons.play_arrow_rounded,
                                    size: item.isRunning ? 15 : 17,
                                    color: pwrFg,
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                // Container name + image
                Text(
                  item.cleanName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.image,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontFamily: 'monospace',
                    color: mutedText,
                  ),
                ),

                const Spacer(),

                // Compact single-line port & source pills
                Row(
                  children: [
                    if (item.compactPortSummary.isNotEmpty) ...[
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: portBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.compactPortSummary,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                              color: portFg,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                    ],
                    Flexible(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: srcBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          item.sourceTag,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: srcFg,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 7),
                Divider(height: 1, thickness: 0.8, color: dividerColor),
                const SizedBox(height: 5),

                // Footer: compact uptime + log icon + overflow menu
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.compactStatusText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 10, color: mutedText),
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: onOpenLogs,
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.article_outlined,
                          semanticLabel: '查看日志',
                          size: 14,
                          color: mutedText,
                        ),
                      ),
                    ),
                    PopupMenuButton<String>(
                      padding: EdgeInsets.zero,
                      iconSize: 15,
                      constraints: const BoxConstraints(minWidth: 128),
                      onSelected: onMenuAction,
                      itemBuilder: (_) => [
                        if (item.isRunning) ...[
                          PopupMenuItem(
                            enabled: !busy,
                            value: 'terminal',
                            child: const Text('打开终端'),
                          ),
                          const PopupMenuItem(value: 'stop', child: Text('停止')),
                          const PopupMenuItem(
                            value: 'restart',
                            child: Text('重启'),
                          ),
                          const PopupMenuItem(
                            value: 'pause',
                            child: Text('暂停'),
                          ),
                        ] else if (item.isPaused) ...[
                          const PopupMenuItem(
                            value: 'unpause',
                            child: Text('恢复运行'),
                          ),
                          const PopupMenuItem(
                            value: 'restart',
                            child: Text('重启'),
                          ),
                        ] else ...[
                          const PopupMenuItem(
                            value: 'start',
                            child: Text('启动'),
                          ),
                          const PopupMenuItem(
                            value: 'restart',
                            child: Text('重启'),
                          ),
                        ],
                        const PopupMenuItem(
                          value: 'copy_id',
                          child: Text('复制短 ID'),
                        ),
                        const PopupMenuItem(
                          value: 'delete',
                          child: Text(
                            '删除容器',
                            style: TextStyle(color: Color(0xFFDC2626)),
                          ),
                        ),
                      ],
                      child: Padding(
                        padding: const EdgeInsets.all(3),
                        child: Icon(
                          Icons.more_vert_rounded,
                          size: 15,
                          color: mutedText,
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
    );
  }
}

Future<Map<String, bool>?> showDeleteContainerDialog(
  BuildContext context, {
  required String containerName,
  bool isDpanelSelf = false,
}) {
  return showDialog<Map<String, bool>>(
    context: context,
    builder: (ctx) => _DeleteContainerDialog(
      containerName: containerName,
      isDpanelSelf: isDpanelSelf,
    ),
  );
}

class _DeleteContainerDialog extends StatefulWidget {
  const _DeleteContainerDialog({
    required this.containerName,
    required this.isDpanelSelf,
  });

  final String containerName;
  final bool isDpanelSelf;

  @override
  State<_DeleteContainerDialog> createState() => _DeleteContainerDialogState();
}

class _DeleteContainerDialogState extends State<_DeleteContainerDialog> {
  bool _deleteImage = false;
  bool _deleteVolume = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        '删除容器 ${widget.containerName}？',
        style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.isDpanelSelf)
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: dangerColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '警告：这是 DPanel 面板自身容器，删除后将立刻断开连接且无法在 App 内恢复！',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: dangerColor,
                  ),
                ),
              ),
            const Text(
              '将强制停止并移除该容器，可按需勾选附加清理项：',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 6),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('同时删除关联镜像'),
              value: _deleteImage,
              onChanged: (v) => setState(() => _deleteImage = v ?? false),
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('同时删除关联匿名卷'),
              value: _deleteVolume,
              onChanged: (v) => setState(() => _deleteVolume = v ?? false),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: dangerColor),
          onPressed: () => Navigator.pop(context, {
            'deleteImage': _deleteImage,
            'deleteVolume': _deleteVolume,
          }),
          child: const Text('确认删除'),
        ),
      ],
    );
  }
}
