import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/compose_models.dart';
import '../../core/providers/app_providers.dart';
import '../logs/deploy_progress_sheet.dart';
import 'compose_providers.dart';

class ComposeDetailPage extends ConsumerStatefulWidget {
  const ComposeDetailPage({super.key, required this.apiId});

  final String apiId;

  @override
  ConsumerState<ComposeDetailPage> createState() => _ComposeDetailPageState();
}

class _ComposeDetailPageState extends ConsumerState<ComposeDetailPage> {
  final Set<int> _revealedEnvIndexes = {};

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final detailAsync = ref.watch(composeDetailProvider(widget.apiId));
    final server = ref.watch(serverSessionProvider).activeServer;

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
        isDark ? const Color(0xFFF87171) : const Color(0xFFEF4444);

    return Scaffold(
      backgroundColor: canvasColor,
      appBar: AppBar(
        backgroundColor: canvasColor,
        surfaceTintColor: Colors.transparent,
        title: Text(
          detailAsync.value?.detail.name.isNotEmpty == true
              ? detailAsync.value!.detail.name
              : 'Compose 详情',
        ),
        actions: [
          IconButton(
            tooltip: '实时日志',
            onPressed: () => context.push(
              '/compose/${Uri.encodeComponent(widget.apiId)}/logs',
            ),
            icon: const Icon(Icons.terminal_rounded, size: 21),
          ),
          IconButton(
            tooltip: '编辑配置',
            onPressed: detailAsync.value == null
                ? null
                : () => _openEditor(detailAsync.value!, initialTab: 0),
            icon: const Icon(Icons.edit_outlined, size: 21),
          ),
          IconButton(
            tooltip: '刷新',
            onPressed: () =>
                ref.invalidate(composeDetailProvider(widget.apiId)),
            icon: const Icon(Icons.refresh_rounded, size: 21),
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
                Icon(Icons.error_outline_rounded, size: 42, color: dangerColor),
                const SizedBox(height: 12),
                Text(
                  err.toString(),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: primaryText, fontSize: 14),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () =>
                      ref.invalidate(composeDetailProvider(widget.apiId)),
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
        data: (data) {
          final item = data.detail;
          final setting = item.setting;
          final palette = _DetailVisualPalette.resolve(setting, isDark);
          final runningCount =
              data.containerList.where((c) => c.isRunning).length;
          final yamlLineCount =
              data.yaml.trim().isEmpty ? 0 : data.yaml.trimRight().split('\n').length;

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(composeDetailProvider(widget.apiId));
              await ref.read(composeDetailProvider(widget.apiId).future);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
              children: [
                // 1. Hero Overview Card + Integrated Control Bar
                Container(
                  decoration: BoxDecoration(
                    color: palette.cardBg,
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(color: palette.borderColor, width: 1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        width: 3.5,
                        child: ColoredBox(color: palette.accent),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(17, 15, 14, 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        item.name.isNotEmpty
                                            ? item.name
                                            : widget.apiId,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.3,
                                          color: primaryText,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    ConstrainedBox(
                                      constraints:
                                          const BoxConstraints(maxWidth: 136),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: palette.badgeBg,
                                          borderRadius:
                                              BorderRadius.circular(8),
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
                                            const SizedBox(width: 5),
                                            Flexible(
                                              child: Text(
                                                palette.statusLabel,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: palette.badgeFg,
                                                  fontSize: 12,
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
                                if (item.title.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    item.title,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: mutedText,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 7,
                                  runSpacing: 6,
                                  children: [
                                    _DetailMetaTag(
                                      icon: Icons.layers_outlined,
                                      label: data.containerList.isNotEmpty
                                          ? '$runningCount/${data.containerList.length} 运行中'
                                          : '${data.serviceNames.length} 个服务',
                                      isDark: isDark,
                                    ),
                                    _DetailMetaTag(
                                      icon: Icons.code_rounded,
                                      label: setting.type,
                                      isDark: isDark,
                                    ),
                                    if (setting.updatedAt.isNotEmpty)
                                      _DetailMetaTag(
                                        icon: Icons.schedule_rounded,
                                        label: setting.updatedAt,
                                        isDark: isDark,
                                      ),
                                  ],
                                ),
                                if (data.workingDir.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () {
                                      Clipboard.setData(
                                        ClipboardData(text: data.workingDir),
                                      );
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(
                                          content: Text('已复制宿主机工作目录'),
                                        ),
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? const Color(0xFF0C0F16)
                                            : const Color(0xFFF4F6F9),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.folder_outlined,
                                            size: 14,
                                            color: mutedText,
                                          ),
                                          const SizedBox(width: 7),
                                          Expanded(
                                            child: Text(
                                              data.workingDir,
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
                                            color: mutedText.withValues(
                                              alpha: 0.7,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                                if (data.error.isNotEmpty ||
                                    setting.message.isNotEmpty) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    width: double.infinity,
                                    padding: const EdgeInsets.all(10),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? const Color(0xFF2B1519)
                                          : const Color(0xFFFEF2F2),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: isDark
                                            ? const Color(0xFF5C242B)
                                            : const Color(0xFFFECACA),
                                      ),
                                    ),
                                    child: Text(
                                      data.error.isNotEmpty
                                          ? data.error
                                          : setting.message,
                                      style: TextStyle(
                                        color: isDark
                                            ? const Color(0xFFFECACA)
                                            : const Color(0xFF991B1B),
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: borderColor.withValues(alpha: 0.8),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 4, 4, 4),
                            child: Row(
                              children: setting.isWaiting
                                  ? [
                                      _HeroActionCell(
                                        icon: Icons.rocket_launch_rounded,
                                        label: '部署启动',
                                        iconColor: const Color(0xFF2563EB),
                                        labelColor: primaryText,
                                        onTap: () =>
                                            _handleDeploy(context, data),
                                      ),
                                      _HeroActionCell(
                                        icon: Icons.edit_outlined,
                                        label: '编辑',
                                        iconColor: primaryText,
                                        labelColor: primaryText,
                                        onTap: () => _openEditor(data),
                                      ),
                                      _HeroActionCell(
                                        icon: Icons.terminal_rounded,
                                        label: '日志',
                                        iconColor: mutedText,
                                        labelColor: primaryText,
                                        onTap: () => context.push(
                                          '/compose/${Uri.encodeComponent(widget.apiId)}/logs',
                                        ),
                                      ),
                                      _HeroActionCell(
                                        icon: Icons.delete_outline_rounded,
                                        label: '销毁',
                                        iconColor: dangerColor,
                                        labelColor: dangerColor,
                                        onTap: () => _handleDestroy(
                                          context,
                                          item,
                                          data.containerList,
                                        ),
                                      ),
                                    ]
                                  : [
                                      _HeroActionCell(
                                        icon: setting.isRunning
                                            ? Icons.stop_rounded
                                            : Icons.play_arrow_rounded,
                                        label: setting.isRunning ? '停止' : '启动',
                                        iconColor: setting.isRunning
                                            ? dangerColor
                                            : const Color(0xFF10B981),
                                        labelColor: primaryText,
                                        onTap: () => setting.isRunning
                                            ? _handleCtrl(
                                                context,
                                                item,
                                                data.containerList,
                                                'stop',
                                                '停止容器',
                                              )
                                            : _handleCtrl(
                                                context,
                                                item,
                                                data.containerList,
                                                'start',
                                                '启动容器',
                                              ),
                                      ),
                                      _HeroActionCell(
                                        icon: Icons.restart_alt_rounded,
                                        label: '重启',
                                        iconColor: primaryText.withValues(
                                          alpha: 0.8,
                                        ),
                                        labelColor: primaryText,
                                        onTap: () => _handleCtrl(
                                          context,
                                          item,
                                          data.containerList,
                                          'restart',
                                          '重启容器',
                                        ),
                                      ),
                                      _HeroActionCell(
                                        icon: Icons.rocket_launch_rounded,
                                        label: '重新部署',
                                        iconColor: const Color(0xFF2563EB),
                                        labelColor: primaryText,
                                        onTap: () =>
                                            _handleDeploy(context, data),
                                      ),
                                      _HeroActionCell(
                                        icon: Icons.delete_outline_rounded,
                                        label: '销毁',
                                        iconColor: dangerColor,
                                        labelColor: dangerColor,
                                        onTap: () => _handleDestroy(
                                          context,
                                          item,
                                          data.containerList,
                                        ),
                                      ),
                                    ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                // 2. Containers & Ports Grouped Card
                _DetailSectionHeader(
                  title: '容器与端口 (${data.containerList.length})',
                  color: mutedText,
                ),
                const SizedBox(height: 8),
                _DetailGroupCard(
                  backgroundColor: cardColor,
                  borderColor: borderColor,
                  children: data.containerList.isEmpty
                      ? [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              data.serviceNames.isEmpty
                                  ? '暂无运行中的容器，点击「部署启动」即可创建。'
                                  : '已定义服务：${data.serviceNames.join(', ')}（尚未部署）',
                              style: TextStyle(fontSize: 13.5, color: mutedText),
                            ),
                          ),
                        ]
                      : [
                          for (var i = 0; i < data.containerList.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: borderColor,
                                indent: 16,
                              ),
                            _ContainerRow(
                              container: data.containerList[i],
                              host: server?.hostForLinks ?? '127.0.0.1',
                              isDark: isDark,
                              primaryText: primaryText,
                              mutedText: mutedText,
                              onOpenUrl: (url) => _openOrCopyPort(context, url),
                              onCopyUrl: (url) {
                                Clipboard.setData(ClipboardData(text: url));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('已复制地址：$url')),
                                );
                              },
                            ),
                          ],
                        ],
                ),

                const SizedBox(height: 20),

                // 3. Environment Variables Grouped Card
                _DetailSectionHeader(
                  title: '环境变量 (${setting.environment.length})',
                  color: mutedText,
                  trailing: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _openEditor(data, initialTab: 1),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Text(
                        '编辑 .env',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFF60A5FA)
                              : const Color(0xFF2563EB),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _DetailGroupCard(
                  backgroundColor: cardColor,
                  borderColor: borderColor,
                  children: setting.environment.isEmpty
                      ? [
                          Padding(
                            padding: const EdgeInsets.all(16),
                            child: Text(
                              '未配置环境变量',
                              style: TextStyle(fontSize: 13.5, color: mutedText),
                            ),
                          ),
                        ]
                      : [
                          for (var i = 0; i < setting.environment.length; i++) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: borderColor,
                                indent: 16,
                              ),
                            _EnvPreviewRow(
                              item: setting.environment[i],
                              revealed: _revealedEnvIndexes.contains(i),
                              primaryText: primaryText,
                              mutedText: mutedText,
                              onToggleReveal: () {
                                setState(() {
                                  if (_revealedEnvIndexes.contains(i)) {
                                    _revealedEnvIndexes.remove(i);
                                  } else {
                                    _revealedEnvIndexes.add(i);
                                  }
                                });
                              },
                            ),
                          ],
                        ],
                ),

                const SizedBox(height: 20),

                // 4. YAML Code Preview Card
                _DetailSectionHeader(
                  title: 'YAML 配置',
                  color: mutedText,
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF11151E),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF222736)
                          : const Color(0xFF1E2534),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 9,
                        ),
                        color: const Color(0xFF171C28),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.description_outlined,
                              size: 14,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'compose.yaml · $yamlLineCount 行',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: Color(0xFFCBD5E1),
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () {
                                Clipboard.setData(
                                  ClipboardData(text: data.yaml),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('已复制 YAML 到剪贴板'),
                                  ),
                                );
                              },
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                child: Text(
                                  '复制',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF94A3B8),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: () => _openEditor(data, initialTab: 0),
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                child: Text(
                                  '编辑',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF60A5FA),
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(13),
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SelectableText(
                            data.yaml.isEmpty ? '# 空配置' : data.yaml.trimRight(),
                            style: const TextStyle(
                              color: Color(0xFFE6EDF3),
                              fontFamily: 'monospace',
                              fontSize: 12,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _openEditor(
    ComposeDetailResponse data, {
    int initialTab = 0,
  }) async {
    final changed = await context.push<bool>(
      '/editor',
      extra: {'editDetail': data, 'initialTab': initialTab},
    );
    if (changed == true) {
      ref.invalidate(composeDetailProvider(widget.apiId));
      ref.invalidate(composeListProvider);
    }
  }

  Future<void> _openOrCopyPort(BuildContext context, String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已复制访问地址：$url')),
        );
      }
    }
  }

  Future<void> _handleDeploy(
    BuildContext context,
    ComposeDetailResponse detail,
  ) async {
    final opts = await showDeployOptionsSheet(
      context,
      availableServices: detail.serviceNames,
    );
    if (opts == null || !context.mounted) return;

    final api = ref.read(activeApiClientProvider);
    if (api == null) return;

    await showComposeProgressSheet(
      context,
      composeApiId: detail.detail.apiId,
      title: '部署 ${detail.detail.name}',
      task: (log) async {
        await api.syncComposeDir(id: detail.detail.apiId);
        if (opts.panelPullImage) {
          await api.pullComposeImagesViaPanel(
            id: detail.detail.apiId,
            yamlText: detail.yaml,
            envItems: detail.detail.setting.environment,
            deployServiceNames: opts.deployServiceNames,
            onLog: log,
          );
        }
        await api.deployCompose(
          id: detail.detail.apiId,
          environment: detail.detail.setting.environment,
          deployServiceName: opts.deployServiceNames,
          createPath: opts.createPath,
          removeOrphans: opts.removeOrphans,
          pullImage: opts.pullImage,
          build: opts.build,
        );
      },
    );
    ref.invalidate(composeDetailProvider(widget.apiId));
    ref.invalidate(composeListProvider);
  }

  Future<void> _handleCtrl(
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
    ref.invalidate(composeDetailProvider(widget.apiId));
    ref.invalidate(composeListProvider);
  }

  Future<void> _handleDestroy(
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

    final ok = await showComposeProgressSheet(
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
    ref.invalidate(composeListProvider);
    if (ok && (opts['deleteData'] == true || !item.isManaged) && context.mounted) {
      context.pop();
    } else {
      ref.invalidate(composeDetailProvider(widget.apiId));
    }
  }
}

class _DetailVisualPalette {
  const _DetailVisualPalette({
    required this.accent,
    required this.cardBg,
    required this.borderColor,
    required this.badgeBg,
    required this.badgeFg,
    required this.statusLabel,
  });

  final Color accent;
  final Color cardBg;
  final Color borderColor;
  final Color badgeBg;
  final Color badgeFg;
  final String statusLabel;

  static _DetailVisualPalette resolve(ComposeSetting setting, bool isDark) {
    return switch (setting.visualState) {
      ComposeVisualState.running => _DetailVisualPalette(
          accent: const Color(0xFF10B981),
          cardBg: isDark ? const Color(0xFF131821) : const Color(0xFFFFFFFF),
          borderColor:
              isDark ? const Color(0xFF1F332D) : const Color(0xFFD1FAE5),
          badgeBg: isDark
              ? const Color(0xFF10B981).withValues(alpha: 0.16)
              : const Color(0xFFECFDF5),
          badgeFg:
              isDark ? const Color(0xFF34D399) : const Color(0xFF047857),
          statusLabel: setting.status.isNotEmpty ? setting.status : '运行中',
        ),
      ComposeVisualState.deploying => _DetailVisualPalette(
          accent: const Color(0xFF3B82F6),
          cardBg: isDark ? const Color(0xFF131826) : const Color(0xFFFFFFFF),
          borderColor:
              isDark ? const Color(0xFF1E3254) : const Color(0xFFDBEAFE),
          badgeBg: isDark
              ? const Color(0xFF3B82F6).withValues(alpha: 0.16)
              : const Color(0xFFEFF6FF),
          badgeFg:
              isDark ? const Color(0xFF60A5FA) : const Color(0xFF1D4ED8),
          statusLabel: '部署中',
        ),
      ComposeVisualState.stopped => _DetailVisualPalette(
          accent: const Color(0xFFF59E0B),
          cardBg: isDark ? const Color(0xFF17161B) : const Color(0xFFFFFDF7),
          borderColor:
              isDark ? const Color(0xFF3A2E1B) : const Color(0xFFFDE68A),
          badgeBg: isDark
              ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
              : const Color(0xFFFEF3C7),
          badgeFg:
              isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
          statusLabel: setting.status.isNotEmpty ? setting.status : '已停止',
        ),
      ComposeVisualState.waiting => _DetailVisualPalette(
          accent: const Color(0xFF94A3B8),
          cardBg: isDark ? const Color(0xFF11141B) : const Color(0xFFF9FAFB),
          borderColor:
              isDark ? const Color(0xFF222736) : const Color(0xFFE2E8F0),
          badgeBg: isDark
              ? const Color(0xFF94A3B8).withValues(alpha: 0.14)
              : const Color(0xFFF1F5F9),
          badgeFg:
              isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569),
          statusLabel: '未部署',
        ),
      ComposeVisualState.error => _DetailVisualPalette(
          accent: const Color(0xFFEF4444),
          cardBg: isDark ? const Color(0xFF1C1417) : const Color(0xFFFFFAFA),
          borderColor:
              isDark ? const Color(0xFF4C1D24) : const Color(0xFFFECACA),
          badgeBg: isDark
              ? const Color(0xFFEF4444).withValues(alpha: 0.16)
              : const Color(0xFFFEF2F2),
          badgeFg:
              isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
          statusLabel: '异常',
        ),
    };
  }
}

class _DetailSectionHeader extends StatelessWidget {
  const _DetailSectionHeader({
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

class _DetailGroupCard extends StatelessWidget {
  const _DetailGroupCard({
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _DetailMetaTag extends StatelessWidget {
  const _DetailMetaTag({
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
          Icon(icon, size: 13, color: fg.withValues(alpha: 0.72)),
          const SizedBox(width: 5),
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

class _HeroActionCell extends StatelessWidget {
  const _HeroActionCell({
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
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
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
                  fontWeight: FontWeight.w500,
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

class _ContainerRow extends StatelessWidget {
  const _ContainerRow({
    required this.container,
    required this.host,
    required this.isDark,
    required this.primaryText,
    required this.mutedText,
    required this.onOpenUrl,
    required this.onCopyUrl,
  });

  final ComposeContainerItem container;
  final String host;
  final bool isDark;
  final Color primaryText;
  final Color mutedText;
  final ValueChanged<String> onOpenUrl;
  final ValueChanged<String> onCopyUrl;

  @override
  Widget build(BuildContext context) {
    final dotColor = container.isRunning
        ? const Color(0xFF10B981)
        : const Color(0xFFF59E0B);
    final portBg = isDark ? const Color(0xFF1B2130) : const Color(0xFFF1F5F9);
    final portAccent =
        isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);

    final uniquePorts = <int>{};
    final publishers = <ContainerPublisher>[];
    for (final p in container.publishers) {
      if (p.publishedPort > 0 && uniquePorts.add(p.publishedPort)) {
        publishers.add(p);
      }
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  container.service.isNotEmpty
                      ? container.service
                      : container.cleanName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: primaryText,
                  ),
                ),
              ),
              if (container.health.isNotEmpty) ...[
                const SizedBox(width: 6),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: dotColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    container.health,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: dotColor,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.only(left: 17),
            child: Text(
              '${container.cleanName} · ${container.status}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: mutedText),
            ),
          ),
          if (publishers.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(left: 17),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: publishers.map((p) {
                  final link = 'http://$host:${p.publishedPort}';
                  return Material(
                    color: portBg,
                    borderRadius: BorderRadius.circular(8),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => onOpenUrl(link),
                      onLongPress: () => onCopyUrl(link),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 5,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              p.displayLabel,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: primaryText.withValues(alpha: 0.88),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.open_in_new_rounded,
                              size: 12,
                              color: portAccent,
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _EnvPreviewRow extends StatelessWidget {
  const _EnvPreviewRow({
    required this.item,
    required this.revealed,
    required this.primaryText,
    required this.mutedText,
    required this.onToggleReveal,
  });

  final ComposeEnvItem item;
  final bool revealed;
  final Color primaryText;
  final Color mutedText;
  final VoidCallback onToggleReveal;

  @override
  Widget build(BuildContext context) {
    final hidden = item.looksSensitive && item.value.isNotEmpty && !revealed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hidden ? '••••••••' : (item.value.isEmpty ? '(空)' : item.value),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    color: mutedText,
                  ),
                ),
              ],
            ),
          ),
          if (item.looksSensitive && item.value.isNotEmpty)
            IconButton(
              tooltip: revealed ? '隐藏' : '显示',
              visualDensity: VisualDensity.compact,
              onPressed: onToggleReveal,
              icon: Icon(
                revealed
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 17,
                color: mutedText,
              ),
            ),
        ],
      ),
    );
  }
}
