import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:re_editor/re_editor.dart';
import 'package:re_highlight/languages/yaml.dart';
import 'package:re_highlight/styles/atom-one-dark.dart';
import 'package:re_highlight/styles/atom-one-light.dart';

import 'yaml_env_utils.dart';

class YamlCodeEditor extends StatefulWidget {
  const YamlCodeEditor({
    super.key,
    required this.controller,
    required this.fontSize,
    this.validation,
    this.hint = '在此输入或粘贴 docker-compose.yml...',
    this.showValidationBar = true,
  });

  final CodeLineEditingController controller;
  final double fontSize;
  final YamlValidationResult? validation;
  final String hint;
  final bool showValidationBar;

  @override
  State<YamlCodeEditor> createState() => _YamlCodeEditorState();
}

class _YamlCodeEditorState extends State<YamlCodeEditor> {
  late final SelectionToolbarController _toolbarController;
  late final FocusNode _editorFocusNode;
  bool _hasSelection = false;
  bool _showFloatingSelectionBar = false;

  @override
  void initState() {
    super.initState();
    _editorFocusNode = FocusNode();
    _hasSelection = !widget.controller.selection.isCollapsed;
    widget.controller.addListener(_onControllerChanged);

    _toolbarController = MobileSelectionToolbarController(
      builder: ({
        required BuildContext context,
        required TextSelectionToolbarAnchors anchors,
        required CodeLineEditingController controller,
        required VoidCallback onDismiss,
        required VoidCallback onRefresh,
      }) {
        // Hide programmatic floating bar if native touch toolbar opens.
        if (_showFloatingSelectionBar) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _showFloatingSelectionBar) {
              setState(() => _showFloatingSelectionBar = false);
            }
          });
        }
        final hasSelection = !controller.selection.isCollapsed;
        final items = <ContextMenuButtonItem>[
          if (hasSelection)
            ContextMenuButtonItem(
              type: ContextMenuButtonType.cut,
              label: '剪切',
              onPressed: () {
                onDismiss();
                _cutSelection();
              },
            ),
          if (hasSelection)
            ContextMenuButtonItem(
              type: ContextMenuButtonType.copy,
              label: '复制',
              onPressed: () {
                onDismiss();
                _copySelectionOrAll();
              },
            ),
          ContextMenuButtonItem(
            type: ContextMenuButtonType.paste,
            label: '粘贴',
            onPressed: () {
              onDismiss();
              _pasteFromClipboard();
            },
          ),
          if (hasSelection)
            ContextMenuButtonItem(
              type: ContextMenuButtonType.delete,
              label: '删除',
              onPressed: () {
                onDismiss();
                _deleteSelection();
              },
            ),
          ContextMenuButtonItem(
            type: ContextMenuButtonType.selectAll,
            label: '全选',
            onPressed: () {
              controller.selectAll();
              onRefresh();
            },
          ),
        ];

        return AdaptiveTextSelectionToolbar.buttonItems(
          anchors: anchors,
          buttonItems: items,
        );
      },
    );
  }

  @override
  void didUpdateWidget(covariant YamlCodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _onControllerChanged();
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onControllerChanged);
    _editorFocusNode.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    final hasSelection = !widget.controller.selection.isCollapsed;
    final nextFloating = hasSelection ? _showFloatingSelectionBar : false;
    if (hasSelection != _hasSelection ||
        nextFloating != _showFloatingSelectionBar) {
      if (mounted) {
        setState(() {
          _hasSelection = hasSelection;
          _showFloatingSelectionBar = nextFloating;
        });
      }
    }
  }

  void _showUndoableSnackBar(String message, {bool allowUndo = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.clearSnackBars();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: Duration(milliseconds: allowUndo ? 3000 : 1200),
        action: allowUndo
            ? SnackBarAction(
                label: '撤销',
                onPressed: () {
                  _editorFocusNode.requestFocus();
                  widget.controller.undo();
                },
              )
            : null,
      ),
    );
  }

  void _handleSelectAll() {
    final controller = widget.controller;
    if (controller.text.isEmpty) {
      _showUndoableSnackBar('当前 YAML 内容为空');
      return;
    }
    _editorFocusNode.requestFocus();
    controller.selectAll();
    setState(() {
      _hasSelection = !controller.selection.isCollapsed;
      _showFloatingSelectionBar = _hasSelection;
    });
  }

  void _clearSelection() {
    final controller = widget.controller;
    final sel = controller.selection;
    controller.selection = CodeLineSelection.collapsed(
      index: sel.extentIndex,
      offset: sel.extentOffset,
    );
    if (mounted) {
      setState(() {
        _hasSelection = false;
        _showFloatingSelectionBar = false;
      });
    }
  }

  void _insertText(String text) {
    _editorFocusNode.requestFocus();
    widget.controller.replaceSelection(text);
  }

  void _outdentCurrentLine() {
    _editorFocusNode.requestFocus();
    final controller = widget.controller;
    final sel = controller.selection;
    final lineIndex = sel.extentIndex;
    if (lineIndex < 0 || lineIndex >= controller.codeLines.length) return;
    final lineText = controller.codeLines[lineIndex].text;
    var removeCount = 0;
    if (lineText.startsWith('  ')) {
      removeCount = 2;
    } else if (lineText.startsWith(' ') || lineText.startsWith('\t')) {
      removeCount = 1;
    }
    if (removeCount == 0) return;
    final updated = lineText.substring(removeCount);
    final newExtentOffset =
        (sel.extentOffset - removeCount).clamp(0, updated.length);
    controller.replaceSelection(
      updated,
      CodeLineSelection(
        baseIndex: lineIndex,
        baseOffset: 0,
        extentIndex: lineIndex,
        extentOffset: lineText.length,
      ),
    );
    controller.selection = CodeLineSelection.collapsed(
      index: lineIndex,
      offset: newExtentOffset,
    );
  }

  Future<void> _copySelectionOrAll() async {
    final controller = widget.controller;
    final isAll = controller.selection.isCollapsed;
    final text = isAll ? controller.text : controller.selectedText;
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    _showUndoableSnackBar(isAll ? '已复制全部 YAML' : '已复制选中内容');
  }

  Future<void> _cutSelection() async {
    final controller = widget.controller;
    if (controller.selection.isCollapsed) return;
    final text = controller.selectedText;
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    controller.deleteSelection();
    if (mounted) {
      setState(() => _showFloatingSelectionBar = false);
    }
    _showUndoableSnackBar('已剪切选中内容', allowUndo: true);
  }

  void _deleteSelection() {
    final controller = widget.controller;
    if (controller.selection.isCollapsed) return;
    controller.deleteSelection();
    if (mounted) {
      setState(() => _showFloatingSelectionBar = false);
    }
    _showUndoableSnackBar('已删除选中内容', allowUndo: true);
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (text == null || text.isEmpty) {
      _showUndoableSnackBar('剪贴板为空');
      return;
    }
    final hadSelection = !widget.controller.selection.isCollapsed;
    _editorFocusNode.requestFocus();
    widget.controller.replaceSelection(text);
    if (mounted && _showFloatingSelectionBar) {
      setState(() => _showFloatingSelectionBar = false);
    }
    if (hadSelection) {
      _showUndoableSnackBar('已粘贴替换选中内容', allowUndo: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    final editorBg = isDark ? const Color(0xFF141821) : const Color(0xFFFAFBFD);
    final dangerColor =
        isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);

    return Column(
      children: [
        if (widget.showValidationBar && widget.validation != null)
          _ValidationBanner(validation: widget.validation!),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(
                child: Container(
                  color: editorBg,
                  child: CodeEditor(
                    controller: widget.controller,
                    focusNode: _editorFocusNode,
                    toolbarController: _toolbarController,
                    wordWrap: false,
                    autocompleteSymbols: true,
                    hint: widget.hint,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                    style: CodeEditorStyle(
                      fontSize: widget.fontSize,
                      fontFamily: 'monospace',
                      fontHeight: 1.45,
                      backgroundColor: editorBg,
                      codeTheme: CodeHighlightTheme(
                        languages: {'yaml': langYaml.themeMode},
                        theme: isDark ? atomOneDarkTheme : atomOneLightTheme,
                      ),
                    ),
                    indicatorBuilder: (
                      context,
                      editingController,
                      chunkController,
                      notifier,
                    ) {
                      return Row(
                        children: [
                          DefaultCodeLineNumber(
                            controller: editingController,
                            notifier: notifier,
                          ),
                          DefaultCodeChunkIndicator(
                            width: 16,
                            controller: chunkController,
                            notifier: notifier,
                          ),
                        ],
                      );
                    },
                    leadingDivider: VerticalDivider(
                      width: 1,
                      color: scheme.outlineVariant.withValues(alpha: 0.4),
                    ),
                  ),
                ),
              ),
              // Floating native-style action bubble shown immediately after Select All
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: IgnorePointer(
                  ignoring: !_showFloatingSelectionBar,
                  child: AnimatedOpacity(
                    opacity: _showFloatingSelectionBar ? 1 : 0,
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    child: AnimatedSlide(
                      offset: _showFloatingSelectionBar
                          ? Offset.zero
                          : const Offset(0, -0.18),
                      duration: const Duration(milliseconds: 160),
                      curve: Curves.easeOutCubic,
                      child: Center(
                        child: CodeEditorTapRegion(
                          child: _FloatingSelectionMenu(
                            isDark: isDark,
                            dangerColor: dangerColor,
                            onCut: _cutSelection,
                            onCopy: _copySelectionOrAll,
                            onPaste: _pasteFromClipboard,
                            onDelete: _deleteSelection,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        // Mobile coding accessory bar (auto-switches to selection mode when text is selected)
        CodeEditorTapRegion(
          child: Container(
            height: 44,
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              border: Border(
                top: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.5),
                ),
              ),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              child: _hasSelection
                  ? SingleChildScrollView(
                      key: const ValueKey('selection_accessory_bar'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      child: Row(
                        children: [
                          _AccessoryKey(
                            label: '复制',
                            icon: Icons.copy_rounded,
                            accentColor: scheme.primary,
                            onTap: _copySelectionOrAll,
                          ),
                          _AccessoryKey(
                            label: '剪切',
                            icon: Icons.content_cut_rounded,
                            onTap: _cutSelection,
                          ),
                          _AccessoryKey(
                            label: '替换粘贴',
                            icon: Icons.content_paste_go_rounded,
                            onTap: _pasteFromClipboard,
                          ),
                          _AccessoryKey(
                            label: '删除',
                            icon: Icons.delete_outline_rounded,
                            accentColor: dangerColor,
                            onTap: _deleteSelection,
                          ),
                          _AccessoryKey(
                            label: '取消选择',
                            icon: Icons.close_rounded,
                            onTap: _clearSelection,
                          ),
                        ],
                      ),
                    )
                  : ListView(
                      key: const ValueKey('normal_accessory_bar'),
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      children: [
                        _AccessoryKey(
                          label: '全选',
                          icon: Icons.select_all_rounded,
                          onTap: _handleSelectAll,
                        ),
                        _AccessoryKey(
                          label: '复制',
                          icon: Icons.copy_rounded,
                          onTap: _copySelectionOrAll,
                        ),
                        _AccessoryKey(
                          label: '粘贴',
                          icon: Icons.content_paste_rounded,
                          onTap: _pasteFromClipboard,
                        ),
                        _AccessoryKey(
                          label: '缩进',
                          icon: Icons.format_indent_increase_rounded,
                          onTap: () => _insertText('  '),
                        ),
                        _AccessoryKey(
                          label: '取消缩进',
                          icon: Icons.format_indent_decrease_rounded,
                          onTap: _outdentCurrentLine,
                        ),
                        _AccessoryKey(
                          label: ': ',
                          onTap: () => _insertText(': '),
                        ),
                        _AccessoryKey(
                          label: '- ',
                          onTap: () => _insertText('- '),
                        ),
                        _AccessoryKey(
                          label: '""',
                          onTap: () => _insertText('""'),
                        ),
                        _AccessoryKey(
                          label: r'${}',
                          onTap: () => _insertText(r'${}'),
                        ),
                        _AccessoryKey(
                          label: '# ',
                          onTap: () => _insertText('# '),
                        ),
                        _AccessoryKey(
                          label: '撤销',
                          icon: Icons.undo_rounded,
                          onTap: widget.controller.undo,
                        ),
                        _AccessoryKey(
                          label: '重做',
                          icon: Icons.redo_rounded,
                          onTap: widget.controller.redo,
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _FloatingSelectionMenu extends StatelessWidget {
  const _FloatingSelectionMenu({
    required this.isDark,
    required this.dangerColor,
    required this.onCut,
    required this.onCopy,
    required this.onPaste,
    required this.onDelete,
  });

  final bool isDark;
  final Color dangerColor;
  final VoidCallback onCut;
  final VoidCallback onCopy;
  final VoidCallback onPaste;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? const Color(0xFF1F2633) : const Color(0xFFFFFFFF);
    final border = isDark ? const Color(0xFF333D52) : const Color(0xFFE2E8F0);
    final fg = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final dividerColor =
        isDark ? const Color(0xFF2D3648) : const Color(0xFFE2E8F0);

    return Material(
      color: bg,
      elevation: isDark ? 8 : 6,
      shadowColor: Colors.black.withValues(alpha: isDark ? 0.5 : 0.16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: IntrinsicHeight(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _FloatingMenuAction(
                label: '剪切',
                icon: Icons.content_cut_rounded,
                color: fg,
                onTap: onCut,
              ),
              VerticalDivider(width: 1, thickness: 1, color: dividerColor),
              _FloatingMenuAction(
                label: '复制',
                icon: Icons.copy_rounded,
                color: fg,
                onTap: onCopy,
              ),
              VerticalDivider(width: 1, thickness: 1, color: dividerColor),
              _FloatingMenuAction(
                label: '粘贴',
                icon: Icons.content_paste_rounded,
                color: fg,
                onTap: onPaste,
              ),
              VerticalDivider(width: 1, thickness: 1, color: dividerColor),
              _FloatingMenuAction(
                label: '删除',
                icon: Icons.delete_outline_rounded,
                color: dangerColor,
                onTap: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingMenuAction extends StatelessWidget {
  const _FloatingMenuAction({
    required this.label,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: color),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ValidationBanner extends StatelessWidget {
  const _ValidationBanner({required this.validation});

  final YamlValidationResult validation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (validation.isValid) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        color: Colors.green.withValues(alpha: 0.12),
        child: Row(
          children: [
            const Icon(
              Icons.check_circle_outline,
              size: 15,
              color: Colors.green,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                'YAML 校验通过 · 识别到 ${validation.services.length} 个服务 (${validation.services.join(', ')})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.green,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: scheme.errorContainer,
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 15, color: scheme.onErrorContainer),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              validation.errorMessage ?? 'YAML 语法有误',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: scheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AccessoryKey extends StatelessWidget {
  const _AccessoryKey({
    required this.label,
    required this.onTap,
    this.icon,
    this.accentColor,
  });

  final String label;
  final IconData? icon;
  final VoidCallback onTap;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = accentColor ?? scheme.onSurface;
    final bg = accentColor != null
        ? accentColor!.withValues(alpha: 0.1)
        : scheme.surface;
    final border = accentColor != null
        ? accentColor!.withValues(alpha: 0.35)
        : scheme.outlineVariant.withValues(alpha: 0.6);

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 14, color: fg),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: fg,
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
