import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/image_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import 'image_providers.dart';
import 'image_pull_sheet.dart';

class ImageDetailPage extends ConsumerStatefulWidget {
  const ImageDetailPage({
    super.key,
    required this.imageId,
    this.summary,
  });

  final String imageId;
  final DockerImageItem? summary;

  @override
  ConsumerState<ImageDetailPage> createState() => _ImageDetailPageState();
}

class _ImageDetailPageState extends ConsumerState<ImageDetailPage> {
  bool _busy = false;
  bool _showAllEnv = false;

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已复制$label'),
        duration: const Duration(milliseconds: 1200),
      ),
    );
  }

  Future<void> _handleUpdate(DockerImageDetail detail) async {
    final tag = detail.repoTags.isNotEmpty ? detail.repoTags.first : '';
    if (tag.isEmpty || tag == 'none' || tag.endsWith(':none')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('无有效标签，请先添加标签后再拉取更新')),
      );
      return;
    }
    final ok = await showImagePullProgressSheet(context, tag: tag);
    if (ok) {
      ref.invalidate(imageDetailProvider(widget.imageId));
      ref.invalidate(imageListProvider);
    }
  }

  void _handleCreateCompose(DockerImageDetail detail) {
    final yaml = detail.generateStarterComposeYaml();
    context.push(
      '/editor',
      extra: {
        'initialName': detail.suggestedComposeName,
        'initialTitle': detail.primaryTag,
        'initialYaml': yaml,
      },
    );
  }

  Future<void> _handleAddTag(DockerImageDetail detail) async {
    final ctrl = TextEditingController(
      text: detail.repoTags.isNotEmpty ? detail.repoTags.first : '',
    );
    final newTag = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '添加新标签',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(fontSize: 13.5, fontFamily: 'monospace'),
          decoration: const InputDecoration(
            hintText: '例如 myrepo/app:v1.0',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (newTag == null || newTag.isEmpty || !mounted) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _busy = true);
    try {
      await api.addImageTag(md5: detail.id, tag: newTag);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已添加标签 $newTag')),
      );
      ref.invalidate(imageDetailProvider(widget.imageId));
      ref.invalidate(imageListProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('添加标签失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleDeleteTag(String tag, int totalTagCount) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '移除标签？',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: Text(
          totalTagCount <= 1
              ? '这是当前镜像的唯一标签，移除后将删除该镜像引用：$tag'
              : '确认移除标签 $tag？（仅解除标签，不影响同 ID 的其他标签）',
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
            child: const Text('确认移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _busy = true);
    try {
      await api.deleteImageTag(tag: tag);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已移除标签 $tag')),
      );
      ref.invalidate(imageListProvider);
      if (totalTagCount <= 1) {
        context.pop();
      } else {
        ref.invalidate(imageDetailProvider(widget.imageId));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('移除标签失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleDeleteImage(DockerImageDetail detail) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: const Text(
          '删除镜像？',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: Text(
          '确认删除镜像 ${detail.primaryTag}（${detail.formattedSize}）？',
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
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _busy = true);
    try {
      await api.deleteImages(md5List: [detail.id]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('镜像已删除')),
      );
      ref.invalidate(imageListProvider);
      context.pop();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('删除失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = SongPorcelainTheme.image(isDark);
    final composePalette = SongPorcelainTheme.compose(isDark);
    final canvasBg = palette.canvasBg;
    final cardBg = palette.cardBg;
    final borderColor = palette.border;
    final primaryText = palette.primaryText;
    final mutedText = palette.mutedText;
    final dangerColor =
        isDark ? const Color(0xFFF07B72) : const Color(0xFFC23B2B);
    final accentBlue = composePalette.accent;

    final detailAsync = ref.watch(imageDetailProvider(widget.imageId));

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: canvasBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.summary?.repoName ?? '镜像详情',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: primaryText,
          ),
        ),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh_rounded, size: 20),
            onPressed: () =>
                ref.invalidate(imageDetailProvider(widget.imageId)),
          ),
        ],
      ),
      body: detailAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline_rounded, size: 36, color: dangerColor),
                const SizedBox(height: 10),
                Text(
                  '加载镜像详情失败',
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
                  onPressed: () =>
                      ref.invalidate(imageDetailProvider(widget.imageId)),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
        data: (detail) {
          final visibleEnv =
              _showAllEnv ? detail.env : detail.env.take(6).toList();
          final inUseCount = widget.summary?.containers ?? 0;

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(imageDetailProvider(widget.imageId));
              await ref.read(imageDetailProvider(widget.imageId).future);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),

                // Hero overview + 4-action bar
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: Text(
                                    detail.primaryTag,
                                    style: TextStyle(
                                      fontSize: 16.5,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: 'monospace',
                                      color: primaryText,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: inUseCount > 0
                                        ? palette.accentSoftBg
                                        : mutedText.withValues(
                                            alpha: isDark ? 0.16 : 0.12,
                                          ),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    inUseCount > 0
                                        ? '使用中 ($inUseCount)'
                                        : '本地镜像',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: inUseCount > 0
                                          ? palette.accent
                                          : mutedText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 11),
                            Wrap(
                              spacing: 7,
                              runSpacing: 6,
                              children: [
                                _InfoPill(
                                  icon: Icons.sd_storage_outlined,
                                  label: detail.formattedSize,
                                  isDark: isDark,
                                ),
                                if (detail.platformLabel.isNotEmpty)
                                  _InfoPill(
                                    icon: Icons.memory_rounded,
                                    label: detail.platformLabel,
                                    isDark: isDark,
                                  ),
                                _InfoPill(
                                  icon: Icons.schedule_rounded,
                                  label: detail.formattedCreated,
                                  isDark: isDark,
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _copy(detail.id, '镜像 ID'),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF15100D)
                                      : const Color(0xFFF7F2EB),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      Icons.fingerprint_rounded,
                                      size: 14,
                                      color: mutedText,
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        detail.id,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontFamily: 'monospace',
                                          color: mutedText,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Icon(
                                      Icons.copy_rounded,
                                      size: 13,
                                      color: mutedText.withValues(alpha: 0.75),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, thickness: 1, color: borderColor),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            _ActionCell(
                              icon: Icons.cloud_download_outlined,
                              label: '拉取更新',
                              iconColor: palette.accent,
                              labelColor: primaryText,
                              onTap: () => _handleUpdate(detail),
                            ),
                            _ActionCell(
                              icon: Icons.rocket_launch_rounded,
                              label: '建 Compose',
                              iconColor: accentBlue,
                              labelColor: primaryText,
                              onTap: () => _handleCreateCompose(detail),
                            ),
                            _ActionCell(
                              icon: Icons.local_offer_outlined,
                              label: '加标签',
                              iconColor: primaryText,
                              labelColor: primaryText,
                              onTap: () => _handleAddTag(detail),
                            ),
                            _ActionCell(
                              icon: Icons.delete_outline_rounded,
                              label: '删除',
                              iconColor: dangerColor,
                              labelColor: dangerColor,
                              onTap: () => _handleDeleteImage(detail),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 18),

                // Tags management
                _SectionHeader(
                  title: '标签管理 (${detail.repoTags.length})',
                  color: mutedText,
                  trailing: TextButton.icon(
                    onPressed: () => _handleAddTag(detail),
                    icon: const Icon(Icons.add_rounded, size: 16),
                    label: const Text('新增标签', style: TextStyle(fontSize: 12.5)),
                  ),
                ),
                const SizedBox(height: 6),
                _GroupCard(
                  bg: cardBg,
                  borderColor: borderColor,
                  child: detail.repoTags.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.all(14),
                          child: Text(
                            '当前无 RepoTags',
                            style: TextStyle(fontSize: 13, color: mutedText),
                          ),
                        )
                      : Column(
                          children: [
                            for (var i = 0; i < detail.repoTags.length; i++) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: borderColor,
                                ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  14,
                                  6,
                                  6,
                                  6,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        detail.repoTags[i],
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w500,
                                          color: primaryText,
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: '复制',
                                      icon: Icon(
                                        Icons.copy_rounded,
                                        size: 16,
                                        color: mutedText,
                                      ),
                                      onPressed: () => _copy(
                                        detail.repoTags[i],
                                        '标签',
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: '移除标签',
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 17,
                                        color: dangerColor,
                                      ),
                                      onPressed: () => _handleDeleteTag(
                                        detail.repoTags[i],
                                        detail.repoTags.length,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                ),

                // Ports & Volumes
                if (detail.exposedPorts.isNotEmpty ||
                    detail.volumes.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _SectionHeader(title: '暴露端口与数据卷', color: mutedText),
                  const SizedBox(height: 6),
                  _GroupCard(
                    bg: cardBg,
                    borderColor: borderColor,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (detail.exposedPorts.isNotEmpty) ...[
                            Text(
                              '暴露端口',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: mutedText,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: detail.exposedPorts
                                  .map(
                                    (p) => Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF1A2233)
                                            : const Color(0xFFEFF6FF),
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Text(
                                        p,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w600,
                                          color: accentBlue,
                                        ),
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                          if (detail.exposedPorts.isNotEmpty &&
                              detail.volumes.isNotEmpty)
                            const SizedBox(height: 12),
                          if (detail.volumes.isNotEmpty) ...[
                            Text(
                              '声明挂载卷',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: mutedText,
                              ),
                            ),
                            const SizedBox(height: 6),
                            for (final v in detail.volumes)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  v,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontFamily: 'monospace',
                                    color: primaryText,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],

                // Runtime command & workdir
                if (detail.entrypoint.isNotEmpty ||
                    detail.cmd.isNotEmpty ||
                    detail.workingDir.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _SectionHeader(title: '运行配置', color: mutedText),
                  const SizedBox(height: 6),
                  _GroupCard(
                    bg: cardBg,
                    borderColor: borderColor,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (detail.workingDir.isNotEmpty)
                            _KeyValueLine(
                              label: '工作目录',
                              value: detail.workingDir,
                              primaryText: primaryText,
                              mutedText: mutedText,
                            ),
                          if (detail.entrypoint.isNotEmpty) ...[
                            if (detail.workingDir.isNotEmpty)
                              const SizedBox(height: 8),
                            _KeyValueLine(
                              label: 'Entrypoint',
                              value: detail.entrypoint.join(' '),
                              primaryText: primaryText,
                              mutedText: mutedText,
                            ),
                          ],
                          if (detail.cmd.isNotEmpty) ...[
                            if (detail.workingDir.isNotEmpty ||
                                detail.entrypoint.isNotEmpty)
                              const SizedBox(height: 8),
                            _KeyValueLine(
                              label: 'Cmd',
                              value: detail.cmd.join(' '),
                              primaryText: primaryText,
                              mutedText: mutedText,
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],

                // Environment variables
                if (detail.env.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  _SectionHeader(
                    title: '默认环境变量 (${detail.env.length})',
                    color: mutedText,
                    trailing: detail.env.length > 6
                        ? TextButton(
                            onPressed: () =>
                                setState(() => _showAllEnv = !_showAllEnv),
                            child: Text(
                              _showAllEnv ? '收起' : '展开全部',
                              style: const TextStyle(fontSize: 12.5),
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(height: 6),
                  _GroupCard(
                    bg: cardBg,
                    borderColor: borderColor,
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < visibleEnv.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 14,
                                thickness: 1,
                                color: borderColor,
                              ),
                            SelectableText(
                              visibleEnv[i],
                              style: TextStyle(
                                fontSize: 12,
                                fontFamily: 'monospace',
                                color: primaryText,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({
    required this.icon,
    required this.label,
    required this.isDark,
  });

  final IconData icon;
  final String label;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF1C2130) : const Color(0xFFF1F5F9);
    final fg = isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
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

class _ActionCell extends StatelessWidget {
  const _ActionCell({
    required this.icon,
    required this.label,
    required this.iconColor,
    required this.labelColor,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color iconColor;
  final Color labelColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: iconColor),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: labelColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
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
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({
    required this.bg,
    required this.borderColor,
    required this.child,
  });

  final Color bg;
  final Color borderColor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class _KeyValueLine extends StatelessWidget {
  const _KeyValueLine({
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
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: mutedText,
          ),
        ),
        const SizedBox(height: 3),
        SelectableText(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontFamily: 'monospace',
            color: primaryText,
          ),
        ),
      ],
    );
  }
}
