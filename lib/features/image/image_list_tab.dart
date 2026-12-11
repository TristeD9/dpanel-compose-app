import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/image_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import 'image_providers.dart';
import 'image_pull_sheet.dart';

enum _ImageFilter { all, inUse, unused }

enum _ImageSort { sizeDesc, createdDesc, nameAsc }

class ImageListTab extends ConsumerStatefulWidget {
  const ImageListTab({super.key});

  @override
  ConsumerState<ImageListTab> createState() => _ImageListTabState();
}

class _ImageListTabState extends ConsumerState<ImageListTab> {
  final _searchCtrl = TextEditingController();
  final _selectedIds = <String>{};
  String _query = '';
  _ImageFilter _filter = _ImageFilter.all;
  _ImageSort _sort = _ImageSort.sizeDesc;
  bool _selectionMode = false;
  bool _busy = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<DockerImageItem> _filterAndSort(List<DockerImageItem> items) {
    final q = _query.trim().toLowerCase();
    final filtered = items.where((item) {
      final matchesFilter = switch (_filter) {
        _ImageFilter.all => true,
        _ImageFilter.inUse => item.isInUse,
        _ImageFilter.unused => !item.isInUse,
      };
      if (!matchesFilter) return false;
      if (q.isEmpty) return true;
      return item.repoTags.any((t) => t.toLowerCase().contains(q)) ||
          item.shortId.toLowerCase().contains(q) ||
          item.id.toLowerCase().contains(q);
    }).toList();

    filtered.sort((a, b) {
      return switch (_sort) {
        _ImageSort.sizeDesc => b.size.compareTo(a.size),
        _ImageSort.createdDesc => b.created.compareTo(a.created),
        _ImageSort.nameAsc =>
          a.primaryTag.toLowerCase().compareTo(b.primaryTag.toLowerCase()),
      };
    });
    return filtered;
  }

  Future<void> _handlePull({String initialTag = ''}) async {
    final req = await showPullImageSheet(context, initialTag: initialTag);
    if (req == null || !mounted) return;
    final ok = await showImagePullProgressSheet(
      context,
      tag: req.tag,
      platform: req.platform,
    );
    if (ok) {
      ref.invalidate(imageListProvider);
    }
  }

  Future<void> _handleQuickUpdate(DockerImageItem item) async {
    if (item.isDangling) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无标签镜像无法直接更新，请先添加标签')),
      );
      return;
    }
    final ok = await showImagePullProgressSheet(
      context,
      tag: item.primaryTag,
    );
    if (ok) {
      ref.invalidate(imageListProvider);
    }
  }

  Future<void> _handleDeleteSingle(DockerImageItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '删除镜像？',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: Text(
          item.isInUse
              ? '镜像 ${item.primaryTag} 正被 ${item.containers} 个容器使用，通常需要先销毁关联容器后才能删除。仍要尝试删除吗？'
              : '确认删除镜像 ${item.primaryTag}（${item.formattedSize}）？',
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
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _runDeleteIds([item.id]);
  }

  Future<void> _handleDeleteSelected() async {
    if (_selectedIds.isEmpty) return;
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          '批量删除 $count 个镜像？',
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: const Text(
          '将尝试移除所有已选镜像，若其中有镜像正被容器占用可能会删除失败。',
          style: TextStyle(fontSize: 13.5, height: 1.45),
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
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ids = _selectedIds.toList();
    final ok = await _runDeleteIds(ids);
    if (ok && mounted) {
      setState(() {
        _selectionMode = false;
        _selectedIds.clear();
      });
    }
  }

  Future<bool> _runDeleteIds(List<String> ids) async {
    final api = ref.read(activeApiClientProvider);
    if (api == null) return false;
    setState(() => _busy = true);
    try {
      await api.deleteImages(md5List: ids);
      if (!mounted) return true;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除 ${ids.length} 个镜像')),
      );
      ref.invalidate(imageListProvider);
      return true;
    } catch (e) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败：$e')),
      );
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handlePrune(List<DockerImageItem> allItems) async {
    final unused = allItems.where((e) => !e.isInUse).toList();
    final reclaimable = unused.fold<int>(0, (sum, e) => sum + e.size);
    final opts = await showPruneImagesDialog(
      context,
      unusedCount: unused.length,
      reclaimableSize: formatImageBytes(reclaimable),
    );
    if (opts == null || !mounted) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _busy = true);
    try {
      await api.pruneImages(
        enableUnuseTag: opts['enableUnuseTag'] ?? true,
        enableDependImage: opts['enableDependImage'] ?? false,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未使用镜像清理完成')),
      );
      ref.invalidate(imageListProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('清理失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = SongPorcelainTheme.image(isDark);
    final canvasBg = palette.canvasBg;
    final cardBg = palette.cardBg;
    final borderColor = palette.border;
    final primaryText = palette.primaryText;
    final mutedText = palette.mutedText;
    final dangerColor =
        isDark ? const Color(0xFFF07B72) : const Color(0xFFC23B2B);
    final reclaimColor =
        isDark ? const Color(0xFFE4B363) : const Color(0xFFC98B38);

    final imageAsync = ref.watch(imageListProvider);
    final allItems = imageAsync.asData?.value ?? const <DockerImageItem>[];
    final filtered = _filterAndSort(allItems);
    final totalSize = allItems.fold<int>(0, (sum, e) => sum + e.size);
    final unusedItems = allItems.where((e) => !e.isInUse).toList();
    final unusedSize = unusedItems.fold<int>(0, (sum, e) => sum + e.size);
    final usedSize = (totalSize - unusedSize).clamp(0, totalSize);
    final usedRatio = totalSize > 0 ? usedSize / totalSize : 0.0;
    final unusedRatio = totalSize > 0 ? unusedSize / totalSize : 0.0;

    final bottomSafe = MediaQuery.paddingOf(context).bottom;
    final listBottomPadding = bottomSafe + LiquidGlassTabBar.barHeight + 28;

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: canvasBg,
        surfaceTintColor: Colors.transparent,
        title: _selectionMode
            ? Text(
                '已选 ${_selectedIds.length} 项',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: primaryText,
                ),
              )
            : Text(
                '镜像',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: primaryText,
                ),
              ),
        leading: _selectionMode
            ? IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => setState(() {
                  _selectionMode = false;
                  _selectedIds.clear();
                }),
              )
            : null,
        actions: _selectionMode
            ? [
                TextButton(
                  onPressed: () {
                    setState(() {
                      final unusedIds = unusedItems.map((e) => e.id).toSet();
                      if (_selectedIds.containsAll(unusedIds) &&
                          unusedIds.isNotEmpty) {
                        _selectedIds.removeAll(unusedIds);
                      } else {
                        _selectedIds.addAll(unusedIds);
                      }
                    });
                  },
                  child: const Text('选未使用'),
                ),
                TextButton(
                  onPressed:
                      _selectedIds.isEmpty || _busy ? null : _handleDeleteSelected,
                  child: Text(
                    '删除',
                    style: TextStyle(
                      color: _selectedIds.isEmpty ? mutedText : dangerColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ]
            : [
                IconButton(
                  tooltip: '清理未使用镜像',
                  icon: Icon(
                    Icons.cleaning_services_outlined,
                    size: 20,
                    color: primaryText,
                  ),
                  onPressed: _busy ? null : () => _handlePrune(allItems),
                ),
                IconButton(
                  tooltip: '批量管理',
                  icon: Icon(
                    Icons.checklist_rounded,
                    size: 21,
                    color: primaryText,
                  ),
                  onPressed: allItems.isEmpty
                      ? null
                      : () => setState(() => _selectionMode = true),
                ),
                IconButton(
                  tooltip: '刷新',
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 21,
                    color: primaryText,
                  ),
                  onPressed: () => ref.read(imageListProvider.notifier).refresh(),
                ),
                IconButton(
                  tooltip: '拉取镜像',
                  icon: Icon(
                    Icons.add_rounded,
                    size: 23,
                    color: primaryText,
                  ),
                  onPressed: _handlePull,
                ),
              ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(imageListProvider.notifier).refresh(),
        child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (_busy)
                    const SliverToBoxAdapter(
                      child: LinearProgressIndicator(minHeight: 2),
                    ),
                  // Compact storage overview bar with 2-color terracotta usage track
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: borderColor),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _StatColumn(
                                    label: '镜像数',
                                    value: '${allItems.length}',
                                    primaryText: primaryText,
                                    mutedText: mutedText,
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 26,
                                  color: borderColor,
                                ),
                                Expanded(
                                  child: _StatColumn(
                                    label: '总占用',
                                    value: formatImageBytes(totalSize),
                                    primaryText: palette.accent,
                                    mutedText: mutedText,
                                  ),
                                ),
                                Container(
                                  width: 1,
                                  height: 26,
                                  color: borderColor,
                                ),
                                Expanded(
                                  child: _StatColumn(
                                    label: '可清理 (${unusedItems.length})',
                                    value: formatImageBytes(unusedSize),
                                    primaryText: unusedItems.isNotEmpty
                                        ? reclaimColor
                                        : primaryText,
                                    mutedText: mutedText,
                                  ),
                                ),
                              ],
                            ),
                            if (totalSize > 0) ...[
                              const SizedBox(height: 9),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: Container(
                                  height: 5.5,
                                  color: isDark
                                      ? const Color(0xFF2A221D)
                                      : const Color(0xFFEFE6DC),
                                  child: Row(
                                    children: [
                                      if (usedRatio > 0)
                                        Flexible(
                                          flex: (usedRatio * 1000).round().clamp(1, 1000),
                                          child: Container(color: palette.accent),
                                        ),
                                      if (unusedRatio > 0)
                                        Flexible(
                                          flex: (unusedRatio * 1000).round().clamp(1, 1000),
                                          child: Container(color: reclaimColor),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  // Search + Filter + Sort
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Column(
                        children: [
                          TextField(
                            controller: _searchCtrl,
                            onChanged: (v) => setState(() => _query = v),
                            style: TextStyle(fontSize: 13.5, color: primaryText),
                            decoration: InputDecoration(
                              hintText: '搜索镜像名、标签或 ID...',
                              hintStyle: TextStyle(
                                color: mutedText,
                                fontSize: 13,
                              ),
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                size: 19,
                                color: mutedText,
                              ),
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                      icon: Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                        color: mutedText,
                                      ),
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() => _query = '');
                                      },
                                    )
                                  : null,
                              filled: true,
                              fillColor: cardBg,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: borderColor),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: borderColor),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          SizedBox(
                            height: 34,
                            child: Row(
                              children: [
                                Expanded(
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: [
                                        _FilterPill(
                                          label: '全部 (${allItems.length})',
                                          selected:
                                              _filter == _ImageFilter.all,
                                          isDark: isDark,
                                          onTap: () => setState(
                                            () => _filter = _ImageFilter.all,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        _FilterPill(
                                          label:
                                              '使用中 (${allItems.length - unusedItems.length})',
                                          selected:
                                              _filter == _ImageFilter.inUse,
                                          isDark: isDark,
                                          onTap: () => setState(
                                            () => _filter = _ImageFilter.inUse,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        _FilterPill(
                                          label: '未使用 (${unusedItems.length})',
                                          selected:
                                              _filter == _ImageFilter.unused,
                                          isDark: isDark,
                                          onTap: () => setState(
                                            () => _filter = _ImageFilter.unused,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                PopupMenuButton<_ImageSort>(
                                  initialValue: _sort,
                                  onSelected: (v) => setState(() => _sort = v),
                                  itemBuilder: (_) => const [
                                    PopupMenuItem(
                                      value: _ImageSort.sizeDesc,
                                      child: Text('按体积从大到小'),
                                    ),
                                    PopupMenuItem(
                                      value: _ImageSort.createdDesc,
                                      child: Text('按创建时间最新'),
                                    ),
                                    PopupMenuItem(
                                      value: _ImageSort.nameAsc,
                                      child: Text('按镜像名称排序'),
                                    ),
                                  ],
                                  child: Container(
                                    height: 30,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                    ),
                                    decoration: BoxDecoration(
                                      color: cardBg,
                                      borderRadius: BorderRadius.circular(9),
                                      border: Border.all(color: borderColor),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.sort_rounded,
                                          size: 14,
                                          color: mutedText,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          switch (_sort) {
                                            _ImageSort.sizeDesc => '体积',
                                            _ImageSort.createdDesc => '时间',
                                            _ImageSort.nameAsc => '名称',
                                          },
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: primaryText,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Body states
                  imageAsync.when(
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
                                '加载镜像列表失败',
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
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: mutedText,
                                ),
                              ),
                              const SizedBox(height: 14),
                              FilledButton.icon(
                                onPressed: () =>
                                    ref.invalidate(imageListProvider),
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
                                    Icons.inventory_2_outlined,
                                    size: 40,
                                    color: mutedText.withValues(alpha: 0.6),
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    allItems.isEmpty
                                        ? '暂无本地镜像'
                                        : '没有符合筛选条件的镜像',
                                    style: TextStyle(
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      color: primaryText,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    allItems.isEmpty
                                        ? '点击右上角「+」拉取新镜像'
                                        : '可尝试清空搜索词或切换筛选状态',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: mutedText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      return SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          2,
                          16,
                          listBottomPadding,
                        ),
                        sliver: SliverList.separated(
                          itemCount: filtered.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final item = filtered[index];
                            final selected = _selectedIds.contains(item.id);
                            return RepaintBoundary(
                              child: _ImageCard(
                                item: item,
                                isDark: isDark,
                                selectionMode: _selectionMode,
                                selected: selected,
                                onTap: () {
                                  if (_selectionMode) {
                                    setState(() {
                                      if (selected) {
                                        _selectedIds.remove(item.id);
                                      } else {
                                        _selectedIds.add(item.id);
                                      }
                                    });
                                    return;
                                  }
                                  context.push(
                                    '/image/${Uri.encodeComponent(item.id)}',
                                    extra: item,
                                  );
                                },
                                onLongPress: () {
                                  setState(() {
                                    _selectionMode = true;
                                    _selectedIds.add(item.id);
                                  });
                                },
                                onUpdate: () => _handleQuickUpdate(item),
                                onCopyTag: () {
                                  Clipboard.setData(
                                    ClipboardData(text: item.primaryTag),
                                  );
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('已复制 ${item.primaryTag}'),
                                      duration:
                                          const Duration(milliseconds: 1200),
                                    ),
                                  );
                                },
                                onDelete: () => _handleDeleteSingle(item),
                              ),
                            );
                          },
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

class _StatColumn extends StatelessWidget {
  const _StatColumn({
    required this.label,
    required this.value,
    required this.primaryText,
    required this.mutedText,
  });

  final String label;
  final String value;
  final Color primaryText;
  final Color mutedText;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            fontFamily: 'monospace',
            color: primaryText,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 11,
            color: mutedText,
          ),
        ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = SongPorcelainTheme.image(isDark);
    final activeBg = palette.accent;
    final activeFg = palette.onAccent;
    final idleBg = palette.cardBg;
    final idleFg = palette.mutedText;
    final border = palette.border;

    return Material(
      color: selected ? activeBg : idleBg,
      borderRadius: BorderRadius.circular(9),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(9),
            border: selected ? null : Border.all(color: border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: selected ? activeFg : idleFg,
            ),
          ),
        ),
      ),
    );
  }
}

class _ImageCard extends StatelessWidget {
  const _ImageCard({
    required this.item,
    required this.isDark,
    required this.selectionMode,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onUpdate,
    required this.onCopyTag,
    required this.onDelete,
  });

  final DockerImageItem item;
  final bool isDark;
  final bool selectionMode;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onUpdate;
  final VoidCallback onCopyTag;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = SongPorcelainTheme.image(isDark);
    final primaryText = palette.primaryText;
    final mutedText = palette.mutedText;
    final cardBg = palette.cardBg;
    final accent = item.isInUse
        ? palette.accent
        : item.isDangling
            ? (isDark ? const Color(0xFFE4B363) : const Color(0xFFC98B38))
            : (isDark ? const Color(0xFF6B5D54) : const Color(0xFFBBA99D));
    final borderColor = selected
        ? palette.accent
        : item.isInUse
            ? palette.accent.withValues(alpha: isDark ? 0.36 : 0.24)
            : palette.border;
    final badgeBg = accent.withValues(alpha: isDark ? 0.18 : 0.12);

    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor, width: selected ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(width: 3.5, color: accent),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 11, 6, 11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (selectionMode) ...[
                            Icon(
                              selected
                                  ? Icons.check_circle_rounded
                                  : Icons.radio_button_unchecked_rounded,
                              size: 19,
                              color: selected ? palette.accent : mutedText,
                            ),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              item.repoName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: primaryText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            item.formattedSize,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                              color: item.isInUse ? palette.accent : primaryText,
                            ),
                          ),
                          if (!selectionMode)
                            PopupMenuButton<String>(
                              icon: Icon(
                                Icons.more_vert_rounded,
                                size: 18,
                                color: mutedText,
                              ),
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(minWidth: 136),
                              onSelected: (v) {
                                switch (v) {
                                  case 'update':
                                    onUpdate();
                                  case 'copy':
                                    onCopyTag();
                                  case 'delete':
                                    onDelete();
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'update',
                                  child: Text('拉取更新'),
                                ),
                                PopupMenuItem(
                                  value: 'copy',
                                  child: Text('复制镜像名'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text(
                                    '删除镜像',
                                    style: TextStyle(color: Color(0xFFDC2626)),
                                  ),
                                ),
                              ],
                            )
                          else
                            const SizedBox(width: 8),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 5,
                        children: [
                          _MetaChip(
                            text: item.tagName,
                            fg: palette.accent,
                            bg: palette.accentSoftBg,
                            mono: true,
                          ),
                          if (item.repoTags.length > 1)
                            _MetaChip(
                              text: '+${item.repoTags.length - 1} 标签',
                              fg: mutedText,
                              bg: mutedText.withValues(alpha: 0.12),
                            ),
                          _MetaChip(
                            text: item.isInUse
                                ? '使用中 · ${item.containers}'
                                : item.isDangling
                                    ? '虚悬镜像'
                                    : '未使用',
                            fg: accent,
                            bg: badgeBg,
                          ),
                          if (item.arch.isNotEmpty)
                            _MetaChip(
                              text: item.arch,
                              fg: mutedText,
                              bg: mutedText.withValues(alpha: 0.11),
                              mono: true,
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Text(
                            item.shortId,
                            style: TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              color: mutedText,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              item.formattedCreatedAt,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                fontSize: 11,
                                color: mutedText,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({
    required this.text,
    required this.fg,
    required this.bg,
    this.mono = false,
  });

  final String text;
  final Color fg;
  final Color bg;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        maxLines: 1,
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
