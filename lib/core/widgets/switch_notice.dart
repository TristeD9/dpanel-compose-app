import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

// Use the root overlay so the notice can sit above the nested tab navigators.
final _notices = Expando<OverlayEntry>();

void showSwitchNotice(
  BuildContext context,
  String message, {
  bool error = false,
}) {
  final overlay = Overlay.of(context, rootOverlay: true);
  _notices[overlay]
    ?..remove()
    ..dispose();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _SwitchNotice(
      message: message,
      error: error,
      onDismiss: () {
        if (_notices[overlay] != entry) return;
        _notices[overlay] = null;
        entry.remove();
        entry.dispose();
      },
    ),
  );
  _notices[overlay] = entry;
  overlay.insert(entry);
}

class _SwitchNotice extends StatefulWidget {
  const _SwitchNotice({
    required this.message,
    required this.error,
    required this.onDismiss,
  });

  final String message;
  final bool error;
  final VoidCallback onDismiss;

  @override
  State<_SwitchNotice> createState() => _SwitchNoticeState();
}

class _SwitchNoticeState extends State<_SwitchNotice>
    with SingleTickerProviderStateMixin {
  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
    reverseDuration: const Duration(milliseconds: 150),
  );
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_timer != null) return;
    _motion.forward();
    final extended =
        widget.error ||
        MediaQuery.accessibleNavigationOf(context) ||
        widget.message.length > 28;
    _timer = Timer(Duration(milliseconds: extended ? 4200 : 1800), () async {
      await _motion.reverse();
      if (mounted) widget.onDismiss();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = _motion.drive(CurveTween(curve: Curves.easeOutCubic));
    return Positioned.fill(
      child: IgnorePointer(
        child: SafeArea(
          minimum: const EdgeInsets.symmetric(horizontal: 20),
          child: Padding(
            padding: EdgeInsets.only(
              bottom:
                  MediaQuery.viewInsetsOf(context).bottom +
                  HomeBarLayout.height +
                  HomeBarLayout.bottomGap +
                  14,
            ),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: FadeTransition(
                opacity: progress,
                child: SlideTransition(
                  position: progress.drive(
                    Tween(begin: const Offset(0, .18), end: Offset.zero),
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: _buildCapsule(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCapsule(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = SongPorcelainTheme.server(dark);
    final accent = widget.error
        ? (dark ? const Color(0xFFFFA59B) : const Color(0xFFAC392F))
        : SongPorcelainTheme.container(dark).accent;
    const radius = BorderRadius.all(Radius.circular(21));
    return Container(
      constraints: const BoxConstraints(maxWidth: 360),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .22 : .10),
            blurRadius: 18,
            offset: const Offset(0, 5),
            spreadRadius: -3,
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: dark ? const Color(0xD9283140) : const Color(0xDCFFFFFF),
              borderRadius: radius,
              border: Border.all(
                color: dark ? Colors.white24 : const Color(0x1A3B4D63),
                width: .8,
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 16, 10),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    widget.error
                        ? Icons.error_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    color: accent,
                    size: 18,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      widget.message,
                      style: TextStyle(
                        inherit: false,
                        fontSize: 13.5,
                        height: 1.45,
                        fontWeight: FontWeight.w500,
                        color: palette.primaryText,
                      ),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
