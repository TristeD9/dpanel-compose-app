import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models/image_models.dart';
import '../../core/providers/app_providers.dart';
import '../../core/ws/dpanel_ws_service.dart';

class PullImageRequest {
  const PullImageRequest({required this.tag, this.platform = ''});

  final String tag;
  final String platform;
}

Future<PullImageRequest?> showPullImageSheet(
  BuildContext context, {
  String initialTag = '',
}) {
  return showGeneralDialog<PullImageRequest>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '拉取镜像',
    barrierColor: Colors.black.withValues(alpha: 0.42),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, _) {
      return SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              12,
              16,
              12,
              MediaQuery.viewInsetsOf(ctx).bottom + 12,
            ),
            child: _PullImageSheetCard(initialTag: initialTag),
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

class _PullImageSheetCard extends ConsumerStatefulWidget {
  const _PullImageSheetCard({this.initialTag = ''});

  final String initialTag;

  @override
  ConsumerState<_PullImageSheetCard> createState() =>
      _PullImageSheetCardState();
}

class _PullImageSheetCardState extends ConsumerState<_PullImageSheetCard> {
  late final TextEditingController _tagCtrl;
  String _platform = '';
  bool _searching = false;
  String? _searchError;
  List<ImageSearchItem> _searchResults = const [];
  bool _hasSearched = false;

  @override
  void initState() {
    super.initState();
    _tagCtrl = TextEditingController(text: widget.initialTag);
  }

  @override
  void dispose() {
    _tagCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchRemote() async {
    final keyword = _tagCtrl.text.trim();
    if (keyword.isEmpty) {
      setState(() => _searchError = '请先输入镜像关键词再搜索');
      return;
    }
    final api = ref.read(activeApiClientProvider);
    if (api == null) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _searchError = null;
      _hasSearched = true;
    });

    try {
      final results = await api.searchImages(keyword: keyword);
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchResults = results;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _searchResults = const [];
        _searchError = e.toString();
      });
    }
  }

  void _submit() {
    final tag = _tagCtrl.text.trim();
    if (tag.isEmpty) {
      setState(() => _searchError = '请输入镜像名称，例如 nginx:alpine');
      return;
    }
    Navigator.pop(
      context,
      PullImageRequest(tag: tag, platform: _platform),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText =
        isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final mutedText =
        isDark ? const Color(0xFF8B93A7) : const Color(0xFF64748B);
    final glassBg = isDark
        ? const Color(0xFF151923).withValues(alpha: 0.92)
        : Colors.white.withValues(alpha: 0.95);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final fieldBg =
        isDark ? const Color(0xFF0F131C) : const Color(0xFFF4F6F9);
    final accent = isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
    final ctaBg = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final ctaFg = isDark ? const Color(0xFF0F172A) : Colors.white;

    const platforms = [
      ('', '默认架构'),
      ('linux/amd64', 'amd64'),
      ('linux/arm64', 'arm64'),
    ];

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 460,
        maxHeight: MediaQuery.sizeOf(context).height * 0.84,
      ),
      child: Material(
        color: Colors.transparent,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              decoration: BoxDecoration(
                color: glassBg,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: borderColor),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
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
                            Icons.cloud_download_outlined,
                            size: 19,
                            color: accent,
                          ),
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '拉取镜像',
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  color: primaryText,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                '通过 DPanel 面板拉取（自动走仓库加速代理）',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: mutedText,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.close_rounded,
                            size: 20,
                            color: mutedText,
                          ),
                          onPressed: () => Navigator.pop(context),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _tagCtrl,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _submit(),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontFamily: 'monospace',
                              color: primaryText,
                            ),
                            decoration: InputDecoration(
                              hintText: '例如 nginx:alpine',
                              hintStyle: TextStyle(
                                color: mutedText.withValues(alpha: 0.7),
                                fontSize: 13,
                              ),
                              filled: true,
                              fillColor: fieldBg,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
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
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          height: 44,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                              side: BorderSide(color: borderColor),
                            ),
                            onPressed: _searching ? null : _searchRemote,
                            child: _searching
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.search_rounded,
                                        size: 16,
                                        color: primaryText,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '搜索',
                                        style: TextStyle(
                                          fontSize: 13,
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
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: platforms.map((p) {
                        final selected = _platform == p.$1;
                        return ChoiceChip(
                          label: Text(
                            p.$2,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: selected,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => setState(() => _platform = p.$1),
                        );
                      }).toList(),
                    ),
                    if (_searchError != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF2B1519)
                              : const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _searchError!,
                          style: TextStyle(
                            fontSize: 12,
                            color: isDark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFB91C1C),
                          ),
                        ),
                      ),
                    ],
                    if (_hasSearched && !_searching && _searchError == null) ...[
                      const SizedBox(height: 10),
                      if (_searchResults.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            '未搜索到匹配镜像，可直接输入完整镜像名拉取',
                            style: TextStyle(fontSize: 12, color: mutedText),
                          ),
                        )
                      else
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 210),
                          child: Container(
                            decoration: BoxDecoration(
                              color: fieldBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: borderColor),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ListView.separated(
                              shrinkWrap: true,
                              itemCount: _searchResults.length,
                              separatorBuilder: (_, _) => Divider(
                                height: 1,
                                thickness: 1,
                                color: borderColor,
                              ),
                              itemBuilder: (context, index) {
                                final item = _searchResults[index];
                                return InkWell(
                                  onTap: () {
                                    _tagCtrl.text = item.name.contains(':')
                                        ? item.name
                                        : '${item.name}:latest';
                                    setState(() => _searchError = null);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 9,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                item.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  fontFamily: 'monospace',
                                                  color: primaryText,
                                                ),
                                              ),
                                            ),
                                            if (item.isOfficial) ...[
                                              const SizedBox(width: 6),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: accent.withValues(
                                                    alpha: 0.14,
                                                  ),
                                                  borderRadius:
                                                      BorderRadius.circular(5),
                                                ),
                                                child: Text(
                                                  '官方',
                                                  style: TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: accent,
                                                  ),
                                                ),
                                              ),
                                            ],
                                            const SizedBox(width: 6),
                                            Icon(
                                              Icons.star_rounded,
                                              size: 13,
                                              color: const Color(0xFFF59E0B),
                                            ),
                                            const SizedBox(width: 2),
                                            Text(
                                              _formatStars(item.starCount),
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: mutedText,
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (item.description.isNotEmpty) ...[
                                          const SizedBox(height: 3),
                                          Text(
                                            item.description,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: mutedText,
                                              height: 1.35,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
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
                            borderRadius: BorderRadius.circular(13),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onPressed: _submit,
                        icon: const Icon(Icons.download_rounded, size: 18),
                        label: const Text('开始拉取'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _formatStars(int count) {
    if (count >= 1000) {
      return '${(count / 1000).toStringAsFixed(1)}k';
    }
    return '$count';
  }
}

Future<bool> showImagePullProgressSheet(
  BuildContext context, {
  required String tag,
  String platform = '',
}) async {
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: false,
    barrierLabel: '拉取镜像进度',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, _) {
      return SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
            child: _ImagePullProgressCard(tag: tag, platform: platform),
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

class _ImagePullProgressCard extends ConsumerStatefulWidget {
  const _ImagePullProgressCard({
    required this.tag,
    this.platform = '',
  });

  final String tag;
  final String platform;

  @override
  ConsumerState<_ImagePullProgressCard> createState() =>
      _ImagePullProgressCardState();
}

class _ImagePullProgressCardState
    extends ConsumerState<_ImagePullProgressCard> {
  StreamSubscription<WsMessage>? _wsSub;
  List<ImagePullLayerProgress> _layers = const [];
  bool _running = true;
  bool _success = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _startPull();
  }

  Future<void> _startPull({bool isRetry = false}) async {
    await _wsSub?.cancel();
    _wsSub = null;
    if (isRetry && mounted) {
      setState(() {
        _running = true;
        _success = false;
        _error = null;
        _layers = const [];
      });
    }

    final api = ref.read(activeApiClientProvider);
    if (api == null) {
      if (mounted) {
        setState(() {
          _running = false;
          _error = '未连接到 DPanel 服务器';
        });
      }
      return;
    }

    final ws = ref.read(wsServiceProvider);
    final activeServer = ref.read(serverSessionProvider).activeServer;
    await ws.ensureConnectedWithFd(activeServer);
    if (!mounted) return;

    final channel = 'image:pull:${widget.tag}';
    _wsSub = ws.streamForType(channel).listen((msg) {
      final parsed = ImagePullLayerProgress.parseFromWsData(msg.data);
      if (parsed.isNotEmpty && mounted) {
        setState(() => _layers = parsed);
      }
    });

    try {
      await api.pullImage(tag: widget.tag, platform: widget.platform);
      if (!mounted) return;
      setState(() {
        _running = false;
        _success = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _success = false;
        _error = e.toString();
      });
    }
  }

  @override
  void dispose() {
    _wsSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryText =
        isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final mutedText =
        isDark ? const Color(0xFF8B93A7) : const Color(0xFF64748B);
    final glassBg = isDark
        ? const Color(0xFF151923).withValues(alpha: 0.92)
        : Colors.white.withValues(alpha: 0.94);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.12)
        : Colors.black.withValues(alpha: 0.08);
    final ctaBg = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final ctaFg = isDark ? const Color(0xFF0F172A) : Colors.white;

    final statusColor = _running
        ? const Color(0xFF3B82F6)
        : _success
            ? const Color(0xFF10B981)
            : const Color(0xFFEF4444);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: 460,
        maxHeight: MediaQuery.sizeOf(context).height * 0.72,
      ),
      child: Material(
        color: Colors.transparent,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: Container(
              decoration: BoxDecoration(
                color: glassBg,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: borderColor),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.16),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Center(
                            child: _running
                                ? SizedBox(
                                    width: 17,
                                    height: 17,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.2,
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
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.tag,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  fontFamily: 'monospace',
                                  color: primaryText,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                _running
                                    ? '正在拉取镜像层...'
                                    : _success
                                        ? '镜像拉取完成'
                                        : '拉取失败',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: _running ? mutedText : statusColor,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!_running)
                          IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: mutedText,
                            ),
                            onPressed: () => Navigator.pop(context, _success),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_error != null)
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF2B1519)
                              : const Color(0xFFFEF2F2),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          _error!,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: isDark
                                ? const Color(0xFFFCA5A5)
                                : const Color(0xFFB91C1C),
                          ),
                        ),
                      )
                    else if (_layers.isEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 18,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0D1117),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            if (_running)
                              const LinearProgressIndicator(minHeight: 3),
                            if (_running) const SizedBox(height: 12),
                            Text(
                              _running
                                  ? '正在连接镜像仓库并解析 Manifest...'
                                  : '镜像已是最新或已拉取成功',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontFamily: 'monospace',
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 240),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D1117),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: _layers.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final layer = _layers[index];
                              final extracting = layer.extracting > 0;
                              final pct = extracting
                                  ? layer.extracting
                                  : layer.downloading;
                              final phase = extracting ? '解压' : '下载';
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          layer.layerId,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            fontFamily: 'monospace',
                                            color: Color(0xFFE2E8F0),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '$phase ${pct.toStringAsFixed(0)}%',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontFamily: 'monospace',
                                          color: extracting
                                              ? const Color(0xFF34D399)
                                              : const Color(0xFF60A5FA),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: (pct / 100).clamp(0.0, 1.0),
                                      minHeight: 4,
                                      backgroundColor:
                                          Colors.white.withValues(alpha: 0.12),
                                      color: extracting
                                          ? const Color(0xFF34D399)
                                          : const Color(0xFF60A5FA),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    if (!_running) ...[
                      const SizedBox(height: 14),
                      if (_success)
                        SizedBox(
                          height: 44,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              elevation: 0,
                              backgroundColor: ctaBg,
                              foregroundColor: ctaFg,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('完成'),
                          ),
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 44,
                                child: OutlinedButton(
                                  style: OutlinedButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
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
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () => _startPull(isRetry: true),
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
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

Future<Map<String, bool>?> showPruneImagesDialog(
  BuildContext context, {
  required int unusedCount,
  required String reclaimableSize,
}) {
  return showDialog<Map<String, bool>>(
    context: context,
    builder: (ctx) => _PruneImagesDialog(
      unusedCount: unusedCount,
      reclaimableSize: reclaimableSize,
    ),
  );
}

class _PruneImagesDialog extends StatefulWidget {
  const _PruneImagesDialog({
    required this.unusedCount,
    required this.reclaimableSize,
  });

  final int unusedCount;
  final String reclaimableSize;

  @override
  State<_PruneImagesDialog> createState() => _PruneImagesDialogState();
}

class _PruneImagesDialogState extends State<_PruneImagesDialog> {
  bool _enableUnuseTag = true;
  bool _enableDependImage = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text(
        '清理未使用镜像？',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '当前检测到 ${widget.unusedCount} 个未被容器使用的镜像（约 ${widget.reclaimableSize}），正在运行或停止中容器引用的镜像不会被删除。',
              style: const TextStyle(fontSize: 13, height: 1.45),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('清理未使用标签'),
              subtitle: const Text('移除未被容器占用的镜像标签'),
              value: _enableUnuseTag,
              onChanged: (v) => setState(() => _enableUnuseTag = v ?? true),
            ),
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('包含依赖层镜像'),
              subtitle: const Text('同步清理未被引用的中间依赖镜像层'),
              value: _enableDependImage,
              onChanged: (v) => setState(() => _enableDependImage = v ?? false),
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
            'enableUnuseTag': _enableUnuseTag,
            'enableDependImage': _enableDependImage,
          }),
          child: const Text('开始清理'),
        ),
      ],
    );
  }
}
