import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../core/ws/dpanel_ws_service.dart';

class ComposeLogPage extends ConsumerStatefulWidget {
  const ComposeLogPage({super.key, required this.apiId});

  final String apiId;

  @override
  ConsumerState<ComposeLogPage> createState() => _ComposeLogPageState();
}

class _ComposeLogPageState extends ConsumerState<ComposeLogPage> {
  static const _lineOptions = [50, 100, 200, 500, 1000];

  final _lines = <String>[];
  final _scrollCtrl = ScrollController();
  final _filterCtrl = TextEditingController();

  StreamSubscription<WsMessage>? _wsSub;
  CancelToken? _logCancelToken;
  late final DpanelWsService _wsService;
  int _lineTotal = 200;
  bool _showTime = true;
  bool _autoScroll = true;
  bool _streaming = false;
  bool _showSearch = false;
  String? _statusHint;

  String get _channelType => 'compose:log:${widget.apiId}';

  @override
  void initState() {
    super.initState();
    _wsService = ref.read(wsServiceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startLogStream());
  }

  @override
  void dispose() {
    _stopLogStream();
    _scrollCtrl.dispose();
    _filterCtrl.dispose();
    super.dispose();
  }

  void _stopLogStream() {
    _wsSub?.cancel();
    _wsSub = null;
    _logCancelToken?.cancel('leave log page');
    _logCancelToken = null;
    _wsService.closeProgress(_channelType);
  }

  Future<void> _startLogStream() async {
    _stopLogStream();
    final api = ref.read(activeApiClientProvider);
    final ws = ref.read(wsServiceProvider);
    if (api == null) return;

    setState(() {
      _lines.clear();
      _streaming = true;
      _statusHint = '正在建立实时日志流...';
    });

    // Ensure WS has a valid fd; wait briefly if connecting.
    if (ws.currentFd == null) {
      final server = ref.read(serverSessionProvider).activeServer;
      if (server != null) {
        await ws.connect(server);
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }

    if (!mounted) return;

    if (ws.currentFd == null) {
      // Fallback to snapshot download mode when WS is unavailable.
      setState(() {
        _statusHint = 'WebSocket 未连接，已切换为快照模式拉取日志';
      });
      try {
        final raw = await api.requestComposeLog(
          id: widget.apiId,
          lineTotal: _lineTotal,
          showTime: _showTime,
          download: true,
        );
        if (!mounted) return;
        setState(() {
          _streaming = false;
          if (raw != null && raw.isNotEmpty) {
            _lines.addAll(_splitCleanLines(raw));
          }
          _statusHint = '快照模式（下拉或点刷新可重新获取）';
        });
        _scrollToBottomIfNeeded();
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _streaming = false;
          _statusHint = '获取日志失败: $e';
        });
      }
      return;
    }

    _wsSub = ws.streamForType(_channelType).listen((msg) {
      final chunk = msg.dataText;
      if (chunk.isEmpty || !mounted) return;
      final incoming = _splitCleanLines(chunk);
      if (incoming.isEmpty) return;
      setState(() {
        _statusHint = '实时流已连接';
        _lines.addAll(incoming);
        if (_lines.length > 3000) {
          _lines.removeRange(0, _lines.length - 3000);
        }
      });
      _scrollToBottomIfNeeded();
    });

    final cancelToken = CancelToken();
    _logCancelToken = cancelToken;

    try {
      await api.requestComposeLog(
        id: widget.apiId,
        lineTotal: _lineTotal,
        showTime: _showTime,
        download: false,
        cancelToken: cancelToken,
      );
      if (mounted) {
        setState(() {
          _streaming = false;
          _statusHint = '日志流已结束';
        });
      }
    } catch (e) {
      if (mounted && !cancelToken.isCancelled) {
        setState(() {
          _streaming = false;
          _statusHint = '日志流中断: $e';
        });
      }
    }
  }

  List<String> _splitCleanLines(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'\x1B\[[0-9;]*[a-zA-Z]'), '');
    return cleaned
        .split(RegExp(r'\r?\n'))
        .where((l) => l.isNotEmpty)
        .toList();
  }

  void _scrollToBottomIfNeeded() {
    if (!_autoScroll) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final keyword = _filterCtrl.text.trim().toLowerCase();
    final visibleLines = keyword.isEmpty
        ? _lines
        : _lines.where((l) => l.toLowerCase().contains(keyword)).toList();

    return Scaffold(
      backgroundColor: const Color(0xFF0E131B),
      appBar: AppBar(
        backgroundColor: const Color(0xFF141B26),
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titleSpacing: 4,
        titleTextStyle: const TextStyle(
          color: Color(0xFFF1F5F9),
          fontSize: 15.5,
          fontWeight: FontWeight.w600,
        ),
        title: _showSearch
            ? TextField(
                controller: _filterCtrl,
                autofocus: true,
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: const InputDecoration(
                  hintText: '过滤日志关键字...',
                  hintStyle: TextStyle(color: Colors.white54),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  filled: false,
                ),
                onChanged: (_) => setState(() {}),
              )
            : const Text('实时容器日志'),
        actions: [
          IconButton(
            tooltip: '搜索过滤',
            onPressed: () {
              setState(() {
                _showSearch = !_showSearch;
                if (!_showSearch) _filterCtrl.clear();
              });
            },
            icon: Icon(_showSearch ? Icons.close : Icons.search_rounded),
          ),
          IconButton(
            tooltip: _autoScroll ? '已锁定自动滚底' : '已暂停自动滚底',
            onPressed: () {
              setState(() => _autoScroll = !_autoScroll);
              if (_autoScroll) _scrollToBottomIfNeeded();
            },
            icon: Icon(
              _autoScroll
                  ? Icons.vertical_align_bottom_rounded
                  : Icons.pause_circle_outline_rounded,
              color: _autoScroll ? Colors.lightBlueAccent : Colors.white70,
            ),
          ),
          PopupMenuButton<String>(
            iconColor: Colors.white,
            onSelected: (value) {
              if (value == 'copy') {
                Clipboard.setData(ClipboardData(text: visibleLines.join('\n')));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已复制当前日志')),
                );
              } else if (value == 'clear') {
                setState(() => _lines.clear());
              } else if (value == 'reload') {
                _startLogStream();
              } else if (value == 'time') {
                setState(() => _showTime = !_showTime);
                _startLogStream();
              } else if (value.startsWith('lines:')) {
                final n = int.tryParse(value.substring(6)) ?? 200;
                setState(() => _lineTotal = n);
                _startLogStream();
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'reload', child: Text('重新连接日志')),
              PopupMenuItem(
                value: 'time',
                child: Text(_showTime ? '隐藏时间戳' : '显示时间戳'),
              ),
              const PopupMenuDivider(),
              for (final n in _lineOptions)
                PopupMenuItem(
                  value: 'lines:$n',
                  child: Text(
                    '拉取最近 $n 行${_lineTotal == n ? ' ✓' : ''}',
                  ),
                ),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'copy', child: Text('复制全部日志')),
              const PopupMenuItem(value: 'clear', child: Text('清空屏幕')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            color: const Color(0xFF1A2230),
            child: Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 8,
                  color: _streaming ? Colors.greenAccent : Colors.grey,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _statusHint ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: Text(
                    '${visibleLines.length} 行 · $_lineTotal 行缓冲',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 11.5,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: visibleLines.isEmpty
                ? Center(
                    child: Text(
                      _streaming ? '正在等待容器日志输出...' : '暂无日志内容',
                      style: const TextStyle(
                        color: Colors.white54,
                        fontFamily: 'monospace',
                      ),
                    ),
                  )
                : SelectionArea(
                    child: ListView.builder(
                      controller: _scrollCtrl,
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                      itemCount: visibleLines.length,
                      itemBuilder: (context, index) {
                        final line = visibleLines[index];
                        final lower = line.toLowerCase();
                        final color = lower.contains('error') ||
                                lower.contains('fatal') ||
                                lower.contains('panic')
                            ? const Color(0xFFFF7B72)
                            : lower.contains('warn')
                                ? const Color(0xFFD29922)
                                : const Color(0xFFE6EDF3);
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 2),
                          child: Text(
                            line,
                            style: TextStyle(
                              color: color,
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              height: 1.4,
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
