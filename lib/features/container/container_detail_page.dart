import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/models/container_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/app_theme.dart';
import '../../core/ws/dpanel_ws_service.dart';
import 'container_list_tab.dart';
import 'container_providers.dart';

class ContainerDetailPage extends ConsumerStatefulWidget {
  const ContainerDetailPage({
    super.key,
    required this.containerId,
    this.summary,
  });

  final String containerId;
  final DockerContainerItem? summary;

  @override
  ConsumerState<ContainerDetailPage> createState() =>
      _ContainerDetailPageState();
}

class _ContainerDetailPageState extends ConsumerState<ContainerDetailPage> {
  StreamSubscription<WsMessage>? _statSub;
  CancelToken? _statCancel;
  Timer? _statFallbackTimer;
  Timer? _statPollTimer;
  late final DpanelWsService _wsService;
  String? _activeStatId;
  String? _activeStatChannel;
  ContainerLiveStats? _liveStats;
  bool _usingPollStats = false;
  bool _busy = false;
  bool _showAllEnv = false;
  bool _revealSecrets = false;

  @override
  void initState() {
    super.initState();
    _wsService = ref.read(wsServiceProvider);
  }

  @override
  void dispose() {
    _stopStats();
    super.dispose();
  }

  void _stopStats() {
    _statSub?.cancel();
    _statSub = null;
    _statCancel?.cancel();
    _statCancel = null;
    _statFallbackTimer?.cancel();
    _statFallbackTimer = null;
    _statPollTimer?.cancel();
    _statPollTimer = null;
    if (_activeStatChannel != null) {
      _wsService.closeProgress(_activeStatChannel!);
      _activeStatChannel = null;
    }
    _activeStatId = null;
    _usingPollStats = false;
  }

  Future<void> _fetchOneShotStat(DockerContainerDetail detail) async {
    final api = ref.read(activeApiClientProvider);
    if (api == null || !mounted || _activeStatId != detail.id) return;
    try {
      final snap = await api.getContainerStatSnapshot(
        containerId: detail.id,
        containerName: detail.cleanName,
        cancelToken: _statCancel,
      );
      if (snap != null && mounted && _activeStatId == detail.id) {
        setState(() {
          _liveStats = snap;
          _usingPollStats = true;
        });
      }
    } catch (_) {}
  }

  void _startStatPollingFallback(DockerContainerDetail detail) {
    if (_statPollTimer != null || !mounted || _activeStatId != detail.id) return;
    unawaited(_fetchOneShotStat(detail));
    _statPollTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (!mounted || _activeStatId != detail.id) {
        _statPollTimer?.cancel();
        _statPollTimer = null;
        return;
      }
      unawaited(_fetchOneShotStat(detail));
    });
  }

  Future<void> _ensureLiveStats(DockerContainerDetail detail) async {
    if (!detail.running || detail.paused) {
      if (_activeStatId != null) _stopStats();
      return;
    }
    if (_activeStatId == detail.id) return;
    _stopStats();
    _activeStatId = detail.id;

    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    final activeServer = ref.read(serverSessionProvider).activeServer;
    final fd = await _wsService.ensureConnectedWithFd(activeServer);
    if (!mounted || _activeStatId != detail.id) return;

    final cancel = CancelToken();
    _statCancel = cancel;

    if (fd == null || fd.isEmpty) {
      _startStatPollingFallback(detail);
      return;
    }

    final channel = 'container:stat:${detail.id}';
    final altChannel = 'container:stat:${detail.cleanName}';
    _activeStatChannel = channel;
    _statSub = _wsService.messages
        .where((m) => m.type == channel || m.type == altChannel)
        .listen((msg) {
      final parsed = ContainerLiveStats.parseFromWsData(msg.data);
      if (parsed != null && mounted) {
        _statFallbackTimer?.cancel();
        _statFallbackTimer = null;
        if (_statPollTimer != null) {
          _statPollTimer?.cancel();
          _statPollTimer = null;
        }
        setState(() {
          _liveStats = parsed;
          _usingPollStats = false;
        });
      }
    });

    // If WS stream yields nothing within 3.5s (e.g. proxy strips AuthorizationFd),
    // automatically fall back to HTTP one-shot stats polling.
    _statFallbackTimer = Timer(const Duration(milliseconds: 3500), () {
      if (mounted && _activeStatId == detail.id && _liveStats == null) {
        _startStatPollingFallback(detail);
      }
    });

    unawaited(
      api
          .requestContainerStats(id: detail.id, cancelToken: cancel)
          .catchError((_) {
        if (mounted && _activeStatId == detail.id && !cancel.isCancelled) {
          _startStatPollingFallback(detail);
        }
      }),
    );
  }

  void _copy(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('已复制$label'),
        duration: const Duration(milliseconds: 1200),
      ),
    );
  }

  Future<void> _openPortUrl(int port) async {
    final baseUrl =
        ref.read(serverSessionProvider).activeServer?.normalizedBaseUrl ?? '';
    final host = Uri.tryParse(baseUrl)?.host ?? '';
    if (host.isEmpty) return;
    final uri = Uri.parse('http://$host:$port');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else if (mounted) {
      _copy(uri.toString(), '访问链接');
    }
  }

  Future<void> _runStatusOp(
    DockerContainerDetail detail,
    String operate,
    String label,
  ) async {
    if (_busy) return;
    if (detail.isDpanelSelf && (operate == 'stop' || operate == 'pause')) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
          title: const Text(
            '高危操作：面板自身容器',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
          ),
          content: Text(
            '容器 ${detail.cleanName} 是 DPanel 面板自身，$label后将断开连接，确定继续吗？',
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
              child: Text('仍要$label'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }

    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _busy = true);
    try {
      await api.containerStatus(md5: detail.cleanName, operate: operate);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('已执行$label'),
          duration: const Duration(milliseconds: 1400),
        ),
      );
      _stopStats();
      ref.invalidate(containerDetailProvider(widget.containerId));
      ref.invalidate(containerListProvider);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$label失败：$e')),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _handleDelete(DockerContainerDetail detail) async {
    final opts = await showDeleteContainerDialog(
      context,
      containerName: detail.cleanName,
      isDpanelSelf: detail.isDpanelSelf,
    );
    if (opts == null || !mounted) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;
    setState(() => _busy = true);
    try {
      _stopStats();
      await api.containerDelete(
        md5: detail.cleanName,
        deleteImage: opts['deleteImage'] ?? false,
        deleteVolume: opts['deleteVolume'] ?? false,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已删除容器 ${detail.cleanName}')),
      );
      ref.invalidate(containerListProvider);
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

  bool _looksSensitive(String envLine) {
    final idx = envLine.indexOf('=');
    final key = (idx > 0 ? envLine.substring(0, idx) : envLine).toUpperCase();
    return key.contains('PASS') ||
        key.contains('SECRET') ||
        key.contains('TOKEN') ||
        key.contains('KEY') ||
        key.contains('PWD');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = SongPorcelainTheme.container(isDark);
    final composePalette = SongPorcelainTheme.compose(isDark);
    final canvasBg = palette.canvasBg;
    final cardBg = palette.cardBg;
    final borderColor = palette.border;
    final primaryText = palette.primaryText;
    final mutedText = palette.mutedText;
    final dangerColor =
        isDark ? const Color(0xFFF07B72) : const Color(0xFFC23B2B);
    final accentBlue = composePalette.accent;

    final detailAsync = ref.watch(containerDetailProvider(widget.containerId));
    final titleName = detailAsync.asData?.value.cleanName ??
        widget.summary?.cleanName ??
        '容器详情';

    return Scaffold(
      backgroundColor: canvasBg,
      appBar: AppBar(
        backgroundColor: canvasBg,
        surfaceTintColor: Colors.transparent,
        title: Text(
          titleName,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: primaryText,
          ),
        ),
        actions: [
          IconButton(
            tooltip: '打开终端',
            icon: const Icon(Icons.terminal_rounded, size: 21),
            onPressed: !_busy && detailAsync.asData?.value.canOpenTerminal == true
                ? () => context.push(
                      '/container/${Uri.encodeComponent(widget.containerId)}/terminal',
                      extra: titleName,
                    )
                : null,
          ),
          IconButton(
            tooltip: '查看日志',
            icon: const Icon(Icons.article_outlined, size: 20),
            onPressed: () => context.push(
              '/container/${Uri.encodeComponent(widget.containerId)}/logs',
              extra: titleName,
            ),
          ),
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh_rounded, size: 20),
            onPressed: () =>
                ref.invalidate(containerDetailProvider(widget.containerId)),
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
                  '加载容器详情失败',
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
                  onPressed: () => ref
                      .invalidate(containerDetailProvider(widget.containerId)),
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
        data: (detail) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _ensureLiveStats(detail);
          });

          final (accent, badgeBg) = switch (detail.visualState) {
            ContainerVisualState.running => (
                palette.accent,
                palette.accentSoftBg,
              ),
            ContainerVisualState.paused => (
                accentBlue,
                composePalette.accentSoftBg,
              ),
            ContainerVisualState.error => (
                dangerColor,
                isDark
                    ? const Color(0xFFC23B2B).withValues(alpha: 0.18)
                    : const Color(0xFFFDECEC),
              ),
            ContainerVisualState.stopped => (
                isDark ? const Color(0xFFE4B363) : const Color(0xFFC07A28),
                isDark
                    ? const Color(0xFFD49B4B).withValues(alpha: 0.18)
                    : const Color(0xFFFBF3E4),
              ),
          };

          final visibleEnv =
              _showAllEnv ? detail.env : detail.env.take(6).toList();
          final stats = _liveStats;

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(containerDetailProvider(widget.containerId));
              await ref.read(containerDetailProvider(widget.containerId).future);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(15, 6, 15, 28),
              children: [
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 10),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),

                // Hero Card
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor, width: 0.8),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(15, 14, 15, 13),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  width: 42,
                                  height: 42,
                                  decoration: BoxDecoration(
                                    color: badgeBg,
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                  child: Icon(
                                    Icons.view_in_ar_rounded,
                                    size: 22,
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
                                        detail.cleanName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                          color: primaryText,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        detail.image,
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
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: badgeBg,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Container(
                                        width: 6,
                                        height: 6,
                                        decoration: BoxDecoration(
                                          color: accent,
                                          shape: BoxShape.circle,
                                        ),
                                      ),
                                      const SizedBox(width: 4.5),
                                      Text(
                                        detail.stateLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: accent,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 11),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                if (widget.summary?.compactStatusText
                                        .isNotEmpty ==
                                    true)
                                  _DetailChip(
                                    label: widget.summary!.compactStatusText,
                                    isDark: isDark,
                                  ),
                                if (detail.restartPolicy.isNotEmpty &&
                                    detail.restartPolicy != 'no')
                                  _DetailChip(
                                    label: detail.restartPolicy,
                                    isDark: isDark,
                                  ),
                                if (detail.isDpanelSelf)
                                  _DetailChip(
                                    label: '面板自身',
                                    isDark: isDark,
                                    bg: composePalette.accentSoftBg,
                                    fg: composePalette.accent,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            InkWell(
                              borderRadius: BorderRadius.circular(9),
                              onTap: () => _copy(detail.id, '容器 ID'),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF0E1614)
                                      : const Color(0xFFF2F7F5),
                                  borderRadius: BorderRadius.circular(9),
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
                      Divider(height: 1, thickness: 0.8, color: borderColor),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            _HeroBtn(
                              icon: detail.running && !detail.paused
                                  ? Icons.crop_square_rounded
                                  : Icons.play_arrow_rounded,
                              label: detail.running && !detail.paused
                                  ? '停止'
                                  : '启动',
                              iconColor: detail.running && !detail.paused
                                  ? dangerColor
                                  : palette.accent,
                              labelColor: primaryText,
                              onTap: () => detail.running && !detail.paused
                                  ? _runStatusOp(detail, 'stop', '停止')
                                  : _runStatusOp(detail, 'start', '启动'),
                            ),
                            _HeroBtn(
                              icon: Icons.refresh_rounded,
                              label: '重启',
                              iconColor: primaryText,
                              labelColor: primaryText,
                              onTap: () =>
                                  _runStatusOp(detail, 'restart', '重启'),
                            ),
                            _HeroBtn(
                              icon: detail.paused
                                  ? Icons.play_circle_outline_rounded
                                  : Icons.pause_rounded,
                              label: detail.paused ? '恢复' : '暂停',
                              iconColor: primaryText,
                              labelColor: primaryText,
                              onTap: detail.running
                                  ? () => detail.paused
                                      ? _runStatusOp(detail, 'unpause', '恢复')
                                      : _runStatusOp(detail, 'pause', '暂停')
                                  : null,
                            ),
                            _HeroBtn(
                              icon: Icons.delete_outline_rounded,
                              label: '删除',
                              iconColor: dangerColor,
                              labelColor: dangerColor,
                              onTap: () => _handleDelete(detail),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // Real-time Resource Monitor (2x2 Grid)
                if (detail.running && !detail.paused) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '实时资源监控',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: mutedText,
                          ),
                        ),
                      ),
                      Text(
                        stats != null
                            ? (_usingPollStats ? '● 定时刷新中' : '● 实时更新中')
                            : '● 连接监控流...',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: stats != null ? palette.accent : mutedText,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: borderColor, width: 0.8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        IntrinsicHeight(
                          child: Row(
                            children: [
                              Expanded(
                                child: _StatCell(
                                  label: 'CPU 使用率',
                                  value: stats != null
                                      ? '${stats.cpuPercent.toStringAsFixed(1)}%'
                                      : '--',
                                  progress: stats != null
                                      ? (stats.cpuPercent / 100).clamp(0.0, 1.0)
                                      : null,
                                  barColor: accentBlue,
                                  primaryText: primaryText,
                                  mutedText: mutedText,
                                  isDark: isDark,
                                ),
                              ),
                              VerticalDivider(
                                width: 1,
                                thickness: 0.8,
                                color: borderColor,
                              ),
                              Expanded(
                                child: _StatCell(
                                  label: '内存占用',
                                  value: stats?.formattedMemUsed ?? '--',
                                  subtitle: stats != null
                                      ? '限额 ${stats.formattedMemLimit} (${stats.memPercent.toStringAsFixed(1)}%)'
                                      : null,
                                  progress: stats != null
                                      ? (stats.memPercent / 100).clamp(0.0, 1.0)
                                      : null,
                                  barColor: palette.accent,
                                  primaryText: primaryText,
                                  mutedText: mutedText,
                                  isDark: isDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(height: 1, thickness: 0.8, color: borderColor),
                        IntrinsicHeight(
                          child: Row(
                            children: [
                              Expanded(
                                child: _StatCell(
                                  label: '网络 I/O',
                                  value: stats != null
                                      ? '↓ ${stats.formattedNetRx}  ↑ ${stats.formattedNetTx}'
                                      : '--',
                                  compactValue: true,
                                  primaryText: primaryText,
                                  mutedText: mutedText,
                                  isDark: isDark,
                                ),
                              ),
                              VerticalDivider(
                                width: 1,
                                thickness: 0.8,
                                color: borderColor,
                              ),
                              Expanded(
                                child: _StatCell(
                                  label: '磁盘读写',
                                  value: stats != null
                                      ? 'R ${stats.formattedBlockRead}  W ${stats.formattedBlockWrite}'
                                      : '--',
                                  compactValue: true,
                                  primaryText: primaryText,
                                  mutedText: mutedText,
                                  isDark: isDark,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Ports & Networks
                if (detail.ports.isNotEmpty || detail.networks.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    '端口与网络',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: mutedText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: borderColor, width: 0.8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (detail.ports.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Wrap(
                              spacing: 7,
                              runSpacing: 7,
                              children: detail.ports.map((p) {
                                return Material(
                                  color: palette.accentSoftBg,
                                  borderRadius: BorderRadius.circular(8),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => _openPortUrl(p.publicPort),
                                    onLongPress: () {
                                      final baseUrl = ref
                                              .read(serverSessionProvider)
                                              .activeServer
                                              ?.normalizedBaseUrl ??
                                          '';
                                      final host =
                                          Uri.tryParse(baseUrl)?.host ?? '';
                                      _copy(
                                        host.isNotEmpty
                                            ? 'http://$host:${p.publicPort}'
                                            : p.mappingLabel,
                                        '端口地址',
                                      );
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 9,
                                        vertical: 5,
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            p.mappingLabel,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              fontFamily: 'monospace',
                                              color: palette.accent,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            Icons.open_in_new_rounded,
                                            size: 12,
                                            color: palette.accent,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        for (var i = 0; i < detail.networks.length; i++) ...[
                          if (i > 0 || detail.ports.isNotEmpty)
                            Divider(
                              height: 1,
                              thickness: 0.8,
                              color: borderColor,
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    detail.networks[i].name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: primaryText,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  detail.networks[i].ipAddress.isNotEmpty
                                      ? detail.networks[i].ipAddress
                                      : '-',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontFamily: 'monospace',
                                    color: mutedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                // Mounts
                if (detail.mounts.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    '目录挂载 (${detail.mounts.length})',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: mutedText,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: borderColor, width: 0.8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < detail.mounts.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 0.8,
                              color: borderColor,
                            ),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        detail.mounts[i].source.isNotEmpty
                                            ? detail.mounts[i].source
                                            : detail.mounts[i].type,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontFamily: 'monospace',
                                          color: mutedText,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '→ ${detail.mounts[i].destination}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w600,
                                          color: primaryText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: detail.mounts[i].rw
                                        ? palette.accentSoftBg
                                        : (isDark
                                            ? const Color(0xFF1B2624)
                                            : const Color(0xFFEDF3F0)),
                                    borderRadius: BorderRadius.circular(5),
                                  ),
                                  child: Text(
                                    detail.mounts[i].rw ? 'rw' : 'ro',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      fontFamily: 'monospace',
                                      color: detail.mounts[i].rw
                                          ? palette.accent
                                          : mutedText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                // Environment Variables
                if (detail.env.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '环境变量 (${detail.env.length})',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: mutedText,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () =>
                            setState(() => _revealSecrets = !_revealSecrets),
                        child: Text(
                          _revealSecrets ? '隐藏敏感值' : '显示明文',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      if (detail.env.length > 6)
                        TextButton(
                          onPressed: () =>
                              setState(() => _showAllEnv = !_showAllEnv),
                          child: Text(
                            _showAllEnv ? '收起' : '展开全部',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Container(
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: borderColor, width: 0.8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        for (var i = 0; i < visibleEnv.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 0.8,
                              color: borderColor,
                            ),
                          Builder(
                            builder: (_) {
                              final raw = visibleEnv[i];
                              final idx = raw.indexOf('=');
                              final k = idx > 0 ? raw.substring(0, idx) : raw;
                              final v = idx > 0 ? raw.substring(idx + 1) : '';
                              final hidden =
                                  !_revealSecrets && _looksSensitive(raw);
                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 13,
                                  vertical: 9,
                                ),
                                child: Row(
                                  children: [
                                    Flexible(
                                      flex: 2,
                                      child: Text(
                                        k,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w700,
                                          color: primaryText,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      flex: 3,
                                      child: Text(
                                        hidden ? '••••••••' : v,
                                        maxLines: 1,
                                        textAlign: TextAlign.right,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          fontFamily: 'monospace',
                                          color: mutedText,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ],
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

class _DetailChip extends StatelessWidget {
  const _DetailChip({
    required this.label,
    required this.isDark,
    this.bg,
    this.fg,
  });

  final String label;
  final bool isDark;
  final Color? bg;
  final Color? fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg ?? (isDark ? const Color(0xFF1C2130) : const Color(0xFFF1F5F9)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color:
              fg ?? (isDark ? const Color(0xFFCBD5E1) : const Color(0xFF475569)),
        ),
      ),
    );
  }
}

class _HeroBtn extends StatelessWidget {
  const _HeroBtn({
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
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Opacity(
          opacity: enabled ? 1.0 : 0.4,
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
      ),
    );
  }
}

class _StatCell extends StatelessWidget {
  const _StatCell({
    required this.label,
    required this.value,
    required this.primaryText,
    required this.mutedText,
    required this.isDark,
    this.subtitle,
    this.progress,
    this.barColor,
    this.compactValue = false,
  });

  final String label;
  final String value;
  final String? subtitle;
  final double? progress;
  final Color? barColor;
  final Color primaryText;
  final Color mutedText;
  final bool isDark;
  final bool compactValue;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11, color: mutedText),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: compactValue ? 12 : 14.5,
              fontWeight: FontWeight.w700,
              fontFamily: 'monospace',
              color: primaryText,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10.5,
                fontFamily: 'monospace',
                color: mutedText,
              ),
            ),
          ],
          if (progress != null && barColor != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 4,
                backgroundColor:
                    isDark ? const Color(0xFF1F2636) : const Color(0xFFEEF2F7),
                color: barColor,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
