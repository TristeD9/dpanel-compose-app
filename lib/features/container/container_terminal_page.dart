import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:xterm/xterm.dart';

import '../../core/network/api_exception.dart';
import '../../core/providers/app_providers.dart';
import '../../core/ws/container_console.dart';

class ContainerTerminalPage extends ConsumerStatefulWidget {
  const ContainerTerminalPage({
    super.key,
    required this.containerId,
    this.containerName,
  });

  final String containerId;
  final String? containerName;

  @override
  ConsumerState<ContainerTerminalPage> createState() =>
      _ContainerTerminalPageState();
}

class _ContainerTerminalPageState extends ConsumerState<ContainerTerminalPage> {
  final _controller = TerminalController();
  final _view = GlobalKey<TerminalViewState>();
  Terminal _terminal = Terminal(maxLines: 3000);
  ContainerConsole? _console;
  StreamSubscription<String>? _subscription;
  String _shell = '/bin/sh';
  String? _message;
  bool _connected = false;
  bool _targetChanged = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_targetChanged) _connect();
    });
  }

  void _close() {
    _terminal.onOutput = null;
    _terminal.onResize = null;
    _subscription?.cancel();
    _subscription = null;
    _console?.close();
    _console = null;
    _connected = false;
  }

  @override
  void dispose() {
    _close();
    _controller.dispose();
    super.dispose();
  }

  void _disconnect(String message) {
    _view.currentState?.closeKeyboard();
    _close();
    setState(() => _message = message);
  }

  Future<void> _connect() async {
    if (_targetChanged || _console != null) return;
    final api = ref.read(activeApiClientProvider);
    if (api == null) {
      _disconnect('请先连接 DPanel 服务器');
      return;
    }
    final console = ContainerConsole(widget.containerId);
    _console = console;
    bool current() => mounted && _console == console;
    _controller.clearSelection();
    setState(() {
      _message = null;
      _terminal = Terminal(maxLines: 3000)
        ..resize(_terminal.viewWidth, _terminal.viewHeight);
    });
    try {
      // Refresh the state (and an expired login) before opening a shell.
      final detail = await api
          .getContainerDetail(md5: widget.containerId)
          .timeout(const Duration(seconds: 15));
      if (!current()) return;
      if (!detail.canOpenTerminal) {
        _disconnect('容器未正常运行，请先启动或恢复容器。');
        return;
      }
      final stream = await console.connect(
        api.profile,
        shell: _shell,
        columns: _terminal.viewWidth,
        rows: _terminal.viewHeight,
      );
      if (!current()) return;
      _terminal.onOutput = console.input;
      _terminal.onResize = (cols, rows, _, _) => console.resize(cols, rows);
      console.resize(_terminal.viewWidth, _terminal.viewHeight);
      var hasOutput = false;
      _subscription = stream.listen(
        (text) {
          if (!current()) return;
          hasOutput = true;
          _terminal.write(text);
        },
        onDone: () {
          if (current()) {
            _disconnect(
              hasOutput ? '终端已断开' : '终端未启动，请确认镜像包含 $_shell，或切换 Shell。',
            );
          }
        },
        onError: (Object _) {
          if (current()) _disconnect('终端连接中断，请检查网络后重连。');
        },
        cancelOnError: true,
      );
      setState(() => _connected = true);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (current()) _view.currentState?.requestKeyboard();
      });
    } on DpanelApiException catch (error) {
      if (current()) _disconnect(error.message);
    } on TimeoutException {
      if (current()) _disconnect('连接超时，请检查服务器和网络。');
    } catch (_) {
      if (current()) _disconnect('无法连接终端，请检查 DPanel 权限及 WebSocket 设置。');
    }
  }

  Future<void> _paste() async {
    final console = _console;
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    if (!mounted ||
        !_connected ||
        console != _console ||
        text == null ||
        text.isEmpty) {
      return;
    }
    if (text.contains(RegExp(r'[\x00-\x1f\x7f]'))) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('粘贴到容器终端'),
          content: const Text('内容含有换行或控制字符，粘贴后可能立即执行命令。请确认来源可信。'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('继续粘贴'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted || console != _console) return;
    }
    _terminal.paste(text);
  }

  Future<void> _copy() async {
    final selection = _controller.selection;
    if (selection == null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('长按并拖动选择要复制的内容')));
      return;
    }
    final text = _terminal.buffer.getText(selection);
    _controller.clearSelection();
    await Clipboard.setData(ClipboardData(text: text));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      serverSessionProvider.select(
        (s) => (s.activeServerId, s.currentEnvName, s.clientRevision),
      ),
      (_, _) {
        _targetChanged = true;
        _disconnect('服务器或 Docker 环境已切换，请返回重新选择容器。');
      },
    );
    const panel = Color(0xFF141D1B);
    const accent = Color(0xFF95DCCA);
    final status = _connected
        ? '已连接'
        : _message == null
        ? '连接中'
        : '已断开';
    return Scaffold(
      backgroundColor: const Color(0xFF0C1211),
      appBar: AppBar(
        titleSpacing: 4,
        backgroundColor: panel,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 15,
          fontWeight: FontWeight.w600,
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '终端 · ${widget.containerName ?? widget.containerId}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '$status · $_shell',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: accent, fontSize: 11),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '复制选中内容',
            onPressed: _copy,
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
          if (!_targetChanged)
            PopupMenuButton<String>(
              tooltip: '终端选项',
              onSelected: (action) {
                if (action == 'disconnect') {
                  _disconnect('终端已断开');
                  return;
                }
                _close();
                _shell = action;
                _connect();
              },
              itemBuilder: (_) => [
                if (_connected)
                  const PopupMenuItem(value: 'disconnect', child: Text('断开连接')),
                for (final shell in ['/bin/sh', '/bin/bash', '/bin/ash'])
                  PopupMenuItem(value: shell, child: Text('新建会话 · $shell')),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                child: TerminalView(
                  _terminal,
                  key: _view,
                  controller: _controller,
                  backgroundOpacity: 0,
                  deleteDetection: true,
                  readOnly: !_connected,
                  textStyle: const TerminalStyle(fontSize: 13, height: 1.28),
                  onKeyEvent: (_, event) {
                    if (event.logicalKey == LogicalKeyboardKey.keyV &&
                        HardwareKeyboard.instance.isControlPressed) {
                      if (event is KeyDownEvent && _connected) _paste();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                ),
              ),
            ),
            if (_message != null)
              ColoredBox(
                color: panel,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _message!,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      if (!_targetChanged)
                        TextButton(
                          onPressed: _connect,
                          style: TextButton.styleFrom(foregroundColor: accent),
                          child: const Text('重连'),
                        ),
                    ],
                  ),
                ),
              )
            else if (!_connected)
              const LinearProgressIndicator(color: accent, minHeight: 2)
            else
              ColoredBox(
                color: panel,
                child: SizedBox(
                  height: 46,
                  width: double.infinity,
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        _key('粘贴', _paste),
                        _key('Ctrl+C', () => _terminal.textInput('\x03')),
                        _key('Tab', () => _terminal.keyInput(TerminalKey.tab)),
                        _key(
                          'Esc',
                          () => _terminal.keyInput(TerminalKey.escape),
                        ),
                        _key(
                          '↑',
                          () => _terminal.keyInput(TerminalKey.arrowUp),
                        ),
                        _key(
                          '↓',
                          () => _terminal.keyInput(TerminalKey.arrowDown),
                        ),
                        _key(
                          '←',
                          () => _terminal.keyInput(TerminalKey.arrowLeft),
                        ),
                        _key(
                          '→',
                          () => _terminal.keyInput(TerminalKey.arrowRight),
                        ),
                        _key('回车', () => _terminal.keyInput(TerminalKey.enter)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _key(String label, VoidCallback onPressed) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: const Color(0xFFB5E9DB),
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.symmetric(horizontal: 10),
    ),
    child: Text(label),
  );
}
