import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/ws/dpanel_ws_service.dart';

class ContainerLogPage extends ConsumerStatefulWidget {
  const ContainerLogPage({
    super.key,
    required this.containerId,
    this.containerName,
  });

  final String containerId;
  final String? containerName;

  @override
  ConsumerState<ContainerLogPage> createState() => _ContainerLogPageState();
}

class _ContainerLogPageState extends ConsumerState<ContainerLogPage> {
  final _scrollCtrl = ScrollController();
  final _lines = <String>[];
  StreamSubscription<WsMessage>? _wsSub;
  CancelToken? _cancelToken;
  Timer? _fallbackTimer;
  late final DpanelWsService _wsService;

  int _lineTotal = 200;
  bool _showTime = true;
  bool _autoScroll = true;
  bool _paused = false;
  bool _streaming = false;
  bool _snapshotFallbackUsed = false;
  String? _statusHint;
  String? _error;

  String get _channelType => 'container:log:${widget.containerId}';

  @override
  void initState() {
    super.initState();
    _wsService = ref.read(wsServiceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startStream());
  }

  @override
  void dispose() {
    _stopStream();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _stopStream() {
    _fallbackTimer?.cancel();
    _fallbackTimer = null;
    _wsSub?.cancel();
    _wsSub = null;
    _cancelToken?.cancel('leave container log page');
    _cancelToken = null;
    _wsService.closeProgress(_channelType);
  }

  Future<void> _loadSnapshot({
    required bool stopStreamingOnFinish,
    String? hint,
  }) async {
    final api = ref.read(activeApiClientProvider);
    if (api == null || !mounted) return;
    _snapshotFallbackUsed = true;
    try {
      final raw = await api.requestContainerLog(
        id: widget.containerId,
        lineTotal: _lineTotal,
        showTime: _showTime,
        download: true,
      );
      if (!mounted) return;
      final cleaned = _stripAnsi(raw ?? '');
      final parsed = cleaned
          .split(RegExp(r'\r?\n'))
          .where((l) => l.isNotEmpty)
          .toList();
      setState(() {
        if (_lines.isEmpty && parsed.isNotEmpty) {
          _lines.addAll(parsed);
          if (_lines.length > 3000) {
            _lines.removeRange(0, _lines.length - 3000);
          }
        }
        if (stopStreamingOnFinish) {
          _streaming = false;
        }
        _error = null;
        _statusHint = hint ??
            (stopStreamingOnFinish
                ? '快照模式 · 共 ${_lines.length} 行（点重连可刷新）'
                : '已加载历史日志 · 持续监听中');
      });
      if (_autoScroll) _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      if (stopStreamingOnFinish) {
        setState(() {
          _streaming = false;
          _error = e.toString();
        });
      }
    }
  }

  Future<void> _startStream() async {
    _stopStream();
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;

    setState(() {
      _lines.clear();
      _error = null;
      _streaming = true;
      _snapshotFallbackUsed = false;
      _statusHint = '正在建立实时日志流...';
    });

    final activeServer = ref.read(serverSessionProvider).activeServer;
    final fd = await _wsService.ensureConnectedWithFd(activeServer);
    if (!mounted) return;

    if (fd == null || fd.isEmpty) {
      await _loadSnapshot(
        stopStreamingOnFinish: true,
        hint: '快照模式（点重连可刷新）',
      );
      return;
    }

    final channel = _channelType;
    final altChannel = widget.containerName?.isNotEmpty == true
        ? 'container:log:${widget.containerName}'
        : '';
    _wsSub = _wsService.messages
        .where(
          (m) =>
              m.type == channel ||
              (altChannel.isNotEmpty && m.type == altChannel),
        )
        .listen((msg) {
      if (_paused || !mounted) return;
      final cleaned = _stripAnsi(msg.dataText);
      if (cleaned.isEmpty) return;
      final incoming = cleaned
          .split(RegExp(r'\r?\n'))
          .where((l) => l.isNotEmpty)
          .toList();
      if (incoming.isEmpty) return;
      _fallbackTimer?.cancel();
      _fallbackTimer = null;
      setState(() {
        _statusHint = null;
        _lines.addAll(incoming);
        if (_lines.length > 3000) {
          _lines.removeRange(0, _lines.length - 3000);
        }
      });
      if (_autoScroll) _scrollToBottom();
    });

    // If WS delivers no log lines within 3s (e.g. proxy strips AuthorizationFd
    // or server only outputs via snapshot), fetch snapshot immediately.
    _fallbackTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _lines.isEmpty && !_snapshotFallbackUsed) {
        unawaited(_loadSnapshot(stopStreamingOnFinish: false));
      }
    });

    final cancel = CancelToken();
    _cancelToken = cancel;
    try {
      await api.requestContainerLog(
        id: widget.containerId,
        lineTotal: _lineTotal,
        showTime: _showTime,
        cancelToken: cancel,
      );
      if (mounted && !cancel.isCancelled) {
        _fallbackTimer?.cancel();
        if (_lines.isEmpty && !_snapshotFallbackUsed) {
          await _loadSnapshot(stopStreamingOnFinish: true);
        } else {
          setState(() => _streaming = false);
        }
      }
    } catch (e) {
      if (mounted && !cancel.isCancelled) {
        _fallbackTimer?.cancel();
        if (_lines.isEmpty && !_snapshotFallbackUsed) {
          await _loadSnapshot(
            stopStreamingOnFinish: true,
            hint: '已自动切换为快照模式',
          );
        } else {
          setState(() {
            _streaming = false;
            _error = e.toString();
          });
        }
      }
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  Future<void> _copyAll() async {
    if (_lines.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: _lines.join('\n')));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制 ${_lines.length} 行日志')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.containerName?.isNotEmpty == true
        ? widget.containerName!
        : (widget.containerId.length > 12
            ? widget.containerId.substring(0, 12)
            : widget.containerId);

    return Scaffold(
      backgroundColor: const Color(0xFF0C1211),
      appBar: AppBar(
        backgroundColor: const Color(0xFF141D1B),
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 4,
        titleTextStyle: const TextStyle(
          color: Color(0xFFF1F8F6),
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '容器日志 · $title',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              _statusHint ??
                  (_streaming
                      ? (_paused ? '已暂停追加' : '实时日志流中 · ${_lines.length} 行')
                      : '共 ${_lines.length} 行'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: Color(0xFFA4BEB7)),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _paused ? '恢复滚动追加' : '暂停追加',
            icon: Icon(
              _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
              size: 20,
            ),
            onPressed: () => setState(() => _paused = !_paused),
          ),
          IconButton(
            tooltip: '复制全部日志',
            icon: const Icon(Icons.copy_rounded, size: 19),
            onPressed: _copyAll,
          ),
          PopupMenuButton<int>(
            tooltip: '日志行数',
            initialValue: _lineTotal,
            onSelected: (v) {
              setState(() => _lineTotal = v);
              _startStream();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 50, child: Text('最近 50 行')),
              PopupMenuItem(value: 200, child: Text('最近 200 行')),
              PopupMenuItem(value: 500, child: Text('最近 500 行')),
              PopupMenuItem(value: 1000, child: Text('最近 1000 行')),
            ],
            icon: const Icon(Icons.tune_rounded, size: 19),
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            color: const Color(0xFF141D1B),
            child: Row(
              children: [
                FilterChip(
                  label: const Text('时间戳', style: TextStyle(fontSize: 11.5)),
                  selected: _showTime,
                  visualDensity: VisualDensity.compact,
                  onSelected: (v) {
                    setState(() => _showTime = v);
                    _startStream();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('自动滚底', style: TextStyle(fontSize: 11.5)),
                  selected: _autoScroll,
                  visualDensity: VisualDensity.compact,
                  onSelected: (v) => setState(() => _autoScroll = v),
                ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _startStream,
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFF95DCCA)),
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('重连', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ),
          if (_error != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              color: const Color(0xFF3B1518),
              child: Text(
                _error!,
                style: const TextStyle(color: Color(0xFFFF7B72), fontSize: 12),
              ),
            ),
          Expanded(
            child: _lines.isEmpty
                ? Center(
                    child: Text(
                      _streaming ? '正在等待容器日志输出...' : '暂无日志输出',
                      style: const TextStyle(
                        color: Color(0xFF8B949E),
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                      ),
                    ),
                  )
                : SelectionArea(
                    child: ListView.builder(
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.all(12),
                      itemCount: _lines.length,
                      itemBuilder: (context, index) {
                        final line = _lines[index];
                        final lower = line.toLowerCase();
                        final color = lower.contains('error') ||
                                lower.contains('fatal') ||
                                lower.contains('exception')
                            ? const Color(0xFFFF7B72)
                            : lower.contains('warn')
                                ? const Color(0xFFE3B341)
                                : const Color(0xFFE6EDF3);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            line,
                            style: TextStyle(
                              color: color,
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              height: 1.42,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

final _ansiRegex = RegExp(r'\x1B\[[0-9;?]*[a-zA-Z]');
String _stripAnsi(String input) => input.replaceAll(_ansiRegex, '');
