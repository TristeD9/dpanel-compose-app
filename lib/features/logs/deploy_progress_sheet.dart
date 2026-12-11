import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/compose_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/ws/dpanel_ws_service.dart';

enum ComposePullMode { none, panel, command }

class DeployOptions {
  const DeployOptions({
    this.createPath = false,
    this.pullMode = ComposePullMode.none,
    this.removeOrphans = false,
    this.build = false,
    this.deployServiceNames = const [],
  });

  final bool createPath;
  final ComposePullMode pullMode;
  final bool removeOrphans;
  final bool build;
  final List<String> deployServiceNames;

  bool get pullImage => pullMode == ComposePullMode.command;
  bool get panelPullImage => pullMode == ComposePullMode.panel;
}

Future<DeployOptions?> showDeployOptionsSheet(
  BuildContext context, {
  List<String> availableServices = const [],
  DeployOptions initial = const DeployOptions(),
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showGeneralDialog<DeployOptions>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭部署选项',
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.24),
    transitionDuration: const Duration(milliseconds: 190),
    pageBuilder: (ctx, _, _) {
      return SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            child: _DeployOptionsCard(
              availableServices: availableServices,
              initial: initial,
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
          child: child,
        ),
      );
    },
  );
}

class _DeployOptionsCard extends StatefulWidget {
  const _DeployOptionsCard({
    required this.availableServices,
    required this.initial,
  });

  final List<String> availableServices;
  final DeployOptions initial;

  @override
  State<_DeployOptionsCard> createState() => _DeployOptionsCardState();
}

class _DeployOptionsCardState extends State<_DeployOptionsCard> {
  late bool _createPath;
  late ComposePullMode _pullMode;
  late bool _removeOrphans;
  late bool _build;
  late Set<String> _selectedServices;

  @override
  void initState() {
    super.initState();
    _createPath = widget.initial.createPath;
    _pullMode = widget.initial.pullMode;
    _removeOrphans = widget.initial.removeOrphans;
    _build = widget.initial.build;
    _selectedServices = widget.initial.deployServiceNames.isEmpty
        ? Set<String>.from(widget.availableServices)
        : Set<String>.from(widget.initial.deployServiceNames);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;

    final glassSurface = isDark
        ? const Color(0xFF151924).withValues(alpha: 0.88)
        : Colors.white.withValues(alpha: 0.90);
    final glassBorder = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.92);
    final groupBg =
        isDark ? const Color(0xFF1B2030).withValues(alpha: 0.72) : const Color(0xFFF6F8FB);
    final groupBorder =
        isDark ? const Color(0xFF283044) : const Color(0xFFE5E7EB);
    final primaryText =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final mutedText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final ctaBg =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF111827);
    final ctaFg =
        isDark ? const Color(0xFF0B0D12) : const Color(0xFFFFFFFF);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight, maxWidth: 480),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.48 : 0.16),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                decoration: BoxDecoration(
                  color: glassSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: glassBorder, width: 1),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: const Color(0xFF2563EB)
                                    .withValues(alpha: isDark ? 0.2 : 0.12),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                Icons.tune_rounded,
                                size: 17,
                                color: isDark
                                    ? const Color(0xFF60A5FA)
                                    : const Color(0xFF2563EB),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '部署选项',
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                      color: primaryText,
                                    ),
                                  ),
                                  Text(
                                    '配置本次 Compose 构建与启动参数',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: mutedText,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭',
                              visualDensity: VisualDensity.compact,
                              onPressed: () => Navigator.pop(context),
                              icon: Icon(
                                Icons.close_rounded,
                                size: 20,
                                color: mutedText,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Material(
                          color: groupBg,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: groupBorder, width: 1),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              _OptionSwitchRow(
                                title: '自动创建挂载目录',
                                subtitle: '宿主机绑定路径不存在时自动建立',
                                value: _createPath,
                                primaryText: primaryText,
                                mutedText: mutedText,
                                onChanged: (v) =>
                                    setState(() => _createPath = v),
                              ),
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: groupBorder,
                                indent: 14,
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 11, 14, 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '强制拉取镜像方式',
                                      style: TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w600,
                                        color: primaryText,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        for (final entry in const [
                                          (ComposePullMode.none, '不拉取'),
                                          (ComposePullMode.panel, '面板拉取'),
                                          (ComposePullMode.command, '命令拉取'),
                                        ]) ...[
                                          if (entry.$1 != ComposePullMode.none)
                                            const SizedBox(width: 6),
                                          Expanded(
                                            child: Material(
                                              color: _pullMode == entry.$1
                                                  ? ctaBg
                                                  : (isDark
                                                      ? const Color(0xFF131722)
                                                      : Colors.white),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(9),
                                                side: BorderSide(
                                                  color: _pullMode == entry.$1
                                                      ? Colors.transparent
                                                      : groupBorder,
                                                ),
                                              ),
                                              clipBehavior: Clip.antiAlias,
                                              child: InkWell(
                                                onTap: () => setState(
                                                  () => _pullMode = entry.$1,
                                                ),
                                                child: SizedBox(
                                                  height: 32,
                                                  child: Padding(
                                                    padding: const EdgeInsets
                                                        .symmetric(
                                                      horizontal: 4,
                                                    ),
                                                    child: FittedBox(
                                                      fit: BoxFit.scaleDown,
                                                      child: Text(
                                                        entry.$2,
                                                        maxLines: 1,
                                                        softWrap: false,
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: _pullMode ==
                                                                  entry.$1
                                                              ? ctaFg
                                                              : primaryText,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      switch (_pullMode) {
                                        ComposePullMode.none =>
                                          '仅当本地缺少镜像时拉取（默认）',
                                        ComposePullMode.panel =>
                                          '部署前先走 DPanel 面板拉取最新镜像（支持面板仓库加速代理）',
                                        ComposePullMode.command =>
                                          '执行 compose up --pull always（走宿主机 Docker 配置）',
                                      },
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: mutedText,
                                        height: 1.35,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: groupBorder,
                                indent: 14,
                              ),
                              _OptionSwitchRow(
                                title: '清理孤儿容器',
                                subtitle: '移除未在当前 YAML 中定义的旧容器',
                                value: _removeOrphans,
                                primaryText: primaryText,
                                mutedText: mutedText,
                                onChanged: (v) =>
                                    setState(() => _removeOrphans = v),
                              ),
                              Divider(
                                height: 1,
                                thickness: 1,
                                color: groupBorder,
                                indent: 14,
                              ),
                              _OptionSwitchRow(
                                title: '仅构建镜像',
                                subtitle: '只执行 build，不立即启动容器',
                                value: _build,
                                primaryText: primaryText,
                                mutedText: mutedText,
                                onChanged: (v) => setState(() => _build = v),
                              ),
                            ],
                          ),
                        ),
                        if (widget.availableServices.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          Padding(
                            padding: const EdgeInsets.only(left: 2),
                            child: Text(
                              '部署服务范围 (${_selectedServices.length}/${widget.availableServices.length})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: mutedText,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 7,
                            runSpacing: 7,
                            children: widget.availableServices.map((svc) {
                              final selected = _selectedServices.contains(svc);
                              return InkWell(
                                borderRadius: BorderRadius.circular(9),
                                onTap: () {
                                  setState(() {
                                    if (selected) {
                                      if (_selectedServices.length > 1) {
                                        _selectedServices.remove(svc);
                                      }
                                    } else {
                                      _selectedServices.add(svc);
                                    }
                                  });
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 150),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected ? ctaBg : groupBg,
                                    borderRadius: BorderRadius.circular(9),
                                    border: Border.all(
                                      color: selected
                                          ? Colors.transparent
                                          : groupBorder,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (selected) ...[
                                        Icon(
                                          Icons.check_rounded,
                                          size: 13,
                                          color: ctaFg,
                                        ),
                                        const SizedBox(width: 4),
                                      ],
                                      Text(
                                        svc,
                                        style: TextStyle(
                                          fontFamily: 'monospace',
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color:
                                              selected ? ctaFg : primaryText,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                        const SizedBox(height: 16),
                        SizedBox(
                          height: 46,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              elevation: 0,
                              backgroundColor: ctaBg,
                              foregroundColor: ctaFg,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              textStyle: const TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onPressed: () {
                              final allSelected = _selectedServices.length ==
                                  widget.availableServices.length;
                              Navigator.pop(
                                context,
                                DeployOptions(
                                  createPath: _createPath,
                                  pullMode: _pullMode,
                                  removeOrphans: _removeOrphans,
                                  build: _build,
                                  deployServiceNames: allSelected
                                      ? const []
                                      : _selectedServices.toList(),
                                ),
                              );
                            },
                            icon: const Icon(
                              Icons.rocket_launch_rounded,
                              size: 17,
                            ),
                            label: const Text('开始部署'),
                          ),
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

class _OptionSwitchRow extends StatelessWidget {
  const _OptionSwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.primaryText,
    required this.mutedText,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final Color primaryText;
  final Color mutedText;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return SwitchListTile.adaptive(
      dense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      title: Text(
        title,
        style: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: primaryText,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 11.5, color: mutedText),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

/// Runs an async compose task (deploy / ctrl / destroy) while streaming
/// live WS `compose:<id>` output and/or local SDK step logs.
Future<bool> showComposeProgressSheet(
  BuildContext context, {
  required String composeApiId,
  required String title,
  required Future<void> Function(void Function(String line) log) task,
  bool requireWs = true,
}) async {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: '执行进度',
    barrierColor: Colors.black.withValues(alpha: isDark ? 0.54 : 0.30),
    transitionDuration: const Duration(milliseconds: 190),
    pageBuilder: (ctx, _, _) {
      return SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            child: _ComposeProgressCard(
              composeApiId: composeApiId,
              title: title,
              task: task,
              requireWs: requireWs,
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
          child: child,
        ),
      );
    },
  );
  return result == true;
}

class _ComposeProgressCard extends ConsumerStatefulWidget {
  const _ComposeProgressCard({
    required this.composeApiId,
    required this.title,
    required this.task,
    required this.requireWs,
  });

  final String composeApiId;
  final String title;
  final Future<void> Function(void Function(String line) log) task;
  final bool requireWs;

  @override
  ConsumerState<_ComposeProgressCard> createState() =>
      _ComposeProgressCardState();
}

class _ComposeProgressCardState extends ConsumerState<_ComposeProgressCard> {
  final _lines = <String>[];
  final _scrollCtrl = ScrollController();
  StreamSubscription<WsMessage>? _wsSub;
  bool _running = true;
  bool _success = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _appendLine(String line) {
    if (line.isEmpty || !mounted) return;
    setState(() {
      _lines.add(line);
      if (_lines.length > 1500) {
        _lines.removeRange(0, _lines.length - 1500);
      }
    });
    _scrollToBottom();
  }

  Future<void> _start({bool isRetry = false}) async {
    await _wsSub?.cancel();
    _wsSub = null;
    if (isRetry && mounted) {
      setState(() {
        _running = true;
        _success = false;
        _error = null;
        _lines.add('--- 正在重试 ---');
      });
      _scrollToBottom();
    }

    final ws = ref.read(wsServiceProvider);
    if (widget.requireWs) {
      final activeServer = ref.read(serverSessionProvider).activeServer;
      // Establish a healthy WS before starting CLI-based commands so reconnects
      // do not interrupt DPanel's server-side progress pipe.
      await ws.ensureConnected(activeServer);
      if (!mounted) return;
    }

    final channelType = 'compose:${widget.composeApiId}';
    _wsSub = ws.streamForType(channelType).listen((msg) {
      final cleaned = _stripAnsi(msg.dataText);
      if (cleaned.isEmpty || !mounted) return;
      final incoming = cleaned
          .split(RegExp(r'\r?\n'))
          .where((l) => l.isNotEmpty)
          .toList();
      if (incoming.isEmpty) return;
      setState(() {
        _lines.addAll(incoming);
        if (_lines.length > 1500) {
          _lines.removeRange(0, _lines.length - 1500);
        }
      });
      _scrollToBottom();
    });

    try {
      await widget.task(_appendLine);
      if (!mounted) return;
      setState(() {
        _running = false;
        _success = true;
        _lines.add('✓ 操作已执行完成');
      });
      _scrollToBottom();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _success = false;
        _error = e.toString();
        _lines.add('✗ 执行失败: $e');
      });
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    _scrollCtrl.dispose();
    super.dispose();
  }

  String _stripAnsi(String input) {
    return input.replaceAll(RegExp(r'\x1B\[[0-9;]*[a-zA-Z]'), '');
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final height = MediaQuery.sizeOf(context).height * 0.66;

    final cardBg = isDark
        ? const Color(0xFF141822).withValues(alpha: 0.92)
        : Colors.white.withValues(alpha: 0.93);
    final cardBorder = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.white.withValues(alpha: 0.92);
    final primaryText =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final mutedText =
        isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);
    final ctaBg =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF111827);
    final ctaFg =
        isDark ? const Color(0xFF0B0D12) : const Color(0xFFFFFFFF);

    final statusColor = _running
        ? const Color(0xFF3B82F6)
        : (_success ? const Color(0xFF10B981) : const Color(0xFFEF4444));
    final statusSubtitle = _running
        ? '正在通过 DPanel 执行，实时接收输出...'
        : (_success ? '执行成功' : '执行失败，请查看下方日志');

    return PopScope(
      canPop: !_running,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: height, maxWidth: 500),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.52 : 0.18),
                blurRadius: 28,
                offset: const Offset(0, 12),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: cardBorder, width: 1),
                ),
                child: Material(
                  color: Colors.transparent,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Header
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                        child: Row(
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              alignment: Alignment.center,
                              child: _running
                                  ? SizedBox(
                                      width: 17,
                                      height: 17,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: statusColor,
                                      ),
                                    )
                                  : Icon(
                                      _success
                                          ? Icons.check_rounded
                                          : Icons.close_rounded,
                                      size: 19,
                                      color: statusColor,
                                    ),
                            ),
                            const SizedBox(width: 11),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    widget.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w700,
                                      color: primaryText,
                                    ),
                                  ),
                                  const SizedBox(height: 1),
                                  Text(
                                    statusSubtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: _running ? mutedText : statusColor,
                                      fontWeight: _running
                                          ? FontWeight.w400
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '复制输出',
                              visualDensity: VisualDensity.compact,
                              onPressed: _lines.isEmpty
                                  ? null
                                  : () {
                                      Clipboard.setData(
                                        ClipboardData(text: _lines.join('\n')),
                                      );
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        const SnackBar(content: Text('已复制输出日志')),
                                      );
                                    },
                              icon: Icon(
                                Icons.copy_rounded,
                                size: 18,
                                color: mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (_error != null)
                        Container(
                          margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF2B1519)
                                : const Color(0xFFFEF2F2),
                            borderRadius: BorderRadius.circular(11),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF5C242B)
                                  : const Color(0xFFFECACA),
                            ),
                          ),
                          child: Text(
                            _error!,
                            style: TextStyle(
                              color: isDark
                                  ? const Color(0xFFFECACA)
                                  : const Color(0xFF991B1B),
                              fontSize: 12.5,
                              height: 1.35,
                            ),
                          ),
                        ),

                      // Terminal panel
                      Expanded(
                        child: Container(
                          margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D1117),
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: isDark
                                  ? const Color(0xFF232A38)
                                  : const Color(0xFF1F2735),
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 7,
                                ),
                                color: const Color(0xFF161B22),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 7,
                                      height: 7,
                                      decoration: BoxDecoration(
                                        color: statusColor,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    const Expanded(
                                      child: Text(
                                        '实时终端输出',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: Color(0xFF8B949E),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${_lines.length} 行',
                                      style: const TextStyle(
                                        color: Color(0xFF6E7681),
                                        fontSize: 11,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: _lines.isEmpty
                                    ? Center(
                                        child: Text(
                                          _running
                                              ? '等待 DPanel 服务端输出...'
                                              : '无输出内容',
                                          style: const TextStyle(
                                            color: Color(0xFF8B949E),
                                            fontFamily: 'monospace',
                                            fontSize: 12,
                                          ),
                                        ),
                                      )
                                    : SelectionArea(
                                        child: ListView.builder(
                                          controller: _scrollCtrl,
                                          padding: const EdgeInsets.all(11),
                                          itemCount: _lines.length,
                                          itemBuilder: (context, index) {
                                            final line = _lines[index];
                                            final lower = line.toLowerCase();
                                            final lineColor = line
                                                        .startsWith('✗') ||
                                                    lower.contains('error') ||
                                                    lower.contains('failed')
                                                ? const Color(0xFFFF7B72)
                                                : line.startsWith('✓')
                                                    ? const Color(0xFF3FB950)
                                                    : lower.contains('warn')
                                                        ? const Color(0xFFE3B341)
                                                        : const Color(0xFFE6EDF3);
                                            return Padding(
                                              padding: const EdgeInsets.only(
                                                bottom: 2,
                                              ),
                                              child: Text(
                                                line,
                                                style: TextStyle(
                                                  color: lineColor,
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
                        ),
                      ),

                      if (!_running)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                          child: _success
                              ? SizedBox(
                                  height: 44,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      elevation: 0,
                                      backgroundColor: ctaBg,
                                      foregroundColor: ctaFg,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      textStyle: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    onPressed: () => Navigator.pop(context, true),
                                    child: const Text('完成'),
                                  ),
                                )
                              : Row(
                                  children: [
                                    Expanded(
                                      child: SizedBox(
                                        height: 44,
                                        child: OutlinedButton(
                                          style: OutlinedButton.styleFrom(
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                          ),
                                          onPressed: () =>
                                              Navigator.pop(context, false),
                                          child: const Text('关闭'),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: SizedBox(
                                        height: 44,
                                        child: ElevatedButton.icon(
                                          style: ElevatedButton.styleFrom(
                                            elevation: 0,
                                            backgroundColor: ctaBg,
                                            foregroundColor: ctaFg,
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(12),
                                            ),
                                            textStyle: const TextStyle(
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          onPressed: () =>
                                              _start(isRetry: true),
                                          icon: const Icon(
                                            Icons.refresh_rounded,
                                            size: 17,
                                          ),
                                          label: const Text('重试'),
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
            ),
          ),
        ),
      ),
    );
  }
}

Future<Map<String, bool>?> showDestroyConfirmDialog(
  BuildContext context, {
  required ComposeItem item,
  int containerCount = 0,
}) {
  return showDialog<Map<String, bool>>(
    context: context,
    builder: (ctx) => _DestroyConfirmDialog(
      item: item,
      containerCount: containerCount,
    ),
  );
}

class _DestroyConfirmDialog extends StatefulWidget {
  const _DestroyConfirmDialog({
    required this.item,
    required this.containerCount,
  });

  final ComposeItem item;
  final int containerCount;

  @override
  State<_DestroyConfirmDialog> createState() => _DestroyConfirmDialogState();
}

class _DestroyConfirmDialogState extends State<_DestroyConfirmDialog> {
  bool _deleteContainer = false;
  bool _deleteImage = false;
  bool _deleteVolume = false;
  bool _deleteData = false;
  bool _deletePath = false;

  bool get _hasContainers => widget.containerCount > 0;

  bool get _hasAnySelection =>
      _deleteContainer ||
      _deleteImage ||
      _deleteVolume ||
      _deleteData ||
      _deletePath;

  Future<void> _showPathLinkageExplainDialog() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);

    final keepPathChecked = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                Icons.info_outline_rounded,
                size: 20,
                color: accent,
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                '已联动勾选「同时删除宿主机配置目录」',
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
        content: const SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'DPanel 服务端每次刷新列表时，都会自动扫描宿主机 Compose 目录下的配置文件。',
                style: TextStyle(fontSize: 13.5, height: 1.48),
              ),
              SizedBox(height: 8),
              Text(
                '如果只删除任务记录而保留配置目录，列表刷新后会立刻被服务端重新扫描并再次出现在任务列表中。',
                style: TextStyle(fontSize: 13.5, height: 1.48),
              ),
              SizedBox(height: 8),
              Text(
                '因此已为你自动联动勾选「同时删除宿主机配置目录」以彻底移除任务。如需保留配置文件，可选择取消勾选目录。',
                style: TextStyle(fontSize: 13.5, height: 1.48),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消勾选目录'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('知道了'),
          ),
        ],
      ),
    );

    if (keepPathChecked == false && mounted) {
      setState(() => _deletePath = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
    final mutedText =
        isDark ? const Color(0xFF8B93A7) : const Color(0xFF64748B);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        '销毁 ${widget.item.name}？',
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '请勾选需要销毁的内容（未勾选时无法确认）：',
              style: TextStyle(fontSize: 13, color: mutedText),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('删除此容器'),
              subtitle: Text(
                _hasContainers
                    ? '停止并移除当前关联的 ${widget.containerCount} 个容器与网络'
                    : '停止并移除当前 Compose 关联的容器与网络',
              ),
              value: _deleteContainer,
              onChanged: (v) {
                final checked = v ?? false;
                setState(() {
                  _deleteContainer = checked;
                  if (!checked) {
                    _deleteImage = false;
                    _deleteVolume = false;
                    if (_hasContainers) {
                      _deleteData = false;
                      _deletePath = false;
                    }
                  }
                });
              },
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('同时删除镜像'),
              value: _deleteImage,
              onChanged: (v) {
                final checked = v ?? false;
                setState(() {
                  _deleteImage = checked;
                  if (checked) _deleteContainer = true;
                });
              },
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('同时删除数据卷 (Volume)'),
              value: _deleteVolume,
              onChanged: (v) {
                final checked = v ?? false;
                setState(() {
                  _deleteVolume = checked;
                  if (checked) _deleteContainer = true;
                });
              },
            ),
            if (widget.item.isManaged) ...[
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('删除 Compose 任务记录'),
                subtitle: const Text('将自动联动勾选宿主机配置目录'),
                value: _deleteData,
                onChanged: (v) async {
                  final checked = v ?? false;
                  final triggeredLinkage = checked && !_deletePath;
                  setState(() {
                    _deleteData = checked;
                    if (checked) {
                      _deletePath = true;
                      if (_hasContainers) _deleteContainer = true;
                    } else {
                      _deletePath = false;
                    }
                  });
                  if (triggeredLinkage) {
                    await _showPathLinkageExplainDialog();
                  }
                },
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('同时删除宿主机配置目录'),
                subtitle: const Text('彻底移除目录及 YAML，防止刷新后自动扫回'),
                value: _deletePath,
                onChanged: (v) {
                  final checked = v ?? false;
                  setState(() {
                    _deletePath = checked;
                    if (checked) {
                      _deleteData = true;
                      if (_hasContainers) _deleteContainer = true;
                    }
                  });
                },
              ),
            ],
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
          onPressed: _hasAnySelection
              ? () => Navigator.pop(context, {
                    'deleteContainer': _deleteContainer,
                    'deleteImage': _deleteImage,
                    'deleteVolume': _deleteVolume,
                    'deleteData': _deleteData,
                    'deletePath': _deletePath,
                  })
              : null,
          child: const Text('确认销毁'),
        ),
      ],
    );
  }
}
