import 'package:flutter/material.dart';

import '../../core/models/compose_models.dart';
import 'yaml_env_utils.dart';

class EnvFormEditor extends StatefulWidget {
  const EnvFormEditor({
    super.key,
    required this.items,
    required this.onChanged,
    required this.onExtractFromYaml,
  });

  final List<ComposeEnvItem> items;
  final ValueChanged<List<ComposeEnvItem>> onChanged;
  final VoidCallback onExtractFromYaml;

  @override
  State<EnvFormEditor> createState() => _EnvFormEditorState();
}

class _EnvFormEditorState extends State<EnvFormEditor> {
  bool _rawMode = false;
  late final TextEditingController _rawTextCtrl;
  final Set<int> _revealedIndexes = {};

  @override
  void initState() {
    super.initState();
    _rawTextCtrl = TextEditingController(
      text: envItemsToDotEnvText(widget.items),
    );
  }

  @override
  void didUpdateWidget(covariant EnvFormEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_rawMode) {
      final synced = envItemsToDotEnvText(widget.items);
      if (_rawTextCtrl.text != synced) {
        _rawTextCtrl.text = synced;
      }
    }
  }

  @override
  void dispose() {
    _rawTextCtrl.dispose();
    super.dispose();
  }

  void _toggleMode(bool toRaw) {
    if (toRaw == _rawMode) return;
    if (toRaw) {
      _rawTextCtrl.text = envItemsToDotEnvText(widget.items);
    } else {
      final parsed = parseDotEnvText(_rawTextCtrl.text, widget.items);
      widget.onChanged(parsed);
    }
    setState(() => _rawMode = toRaw);
  }

  void _addItem() {
    if (_rawMode) {
      _toggleMode(false);
    }
    widget.onChanged([
      ...widget.items,
      const ComposeEnvItem(name: '', value: ''),
    ]);
  }

  void _updateItem(int index, ComposeEnvItem next) {
    final copy = List<ComposeEnvItem>.from(widget.items);
    copy[index] = next;
    widget.onChanged(copy);
  }

  void _removeItem(int index) {
    final copy = List<ComposeEnvItem>.from(widget.items)..removeAt(index);
    widget.onChanged(copy);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: () {
                        if (_rawMode) _toggleMode(false);
                        widget.onExtractFromYaml();
                      },
                      style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                      label: const Text('扫描 \${VAR}'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _addItem,
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('新增'),
                    ),
                  ],
                ),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  segments: const [
                    ButtonSegment(value: false, label: Text('表单')),
                    ButtonSegment(value: true, label: Text('文本')),
                  ],
                  selected: {_rawMode},
                  onSelectionChanged: (set) => _toggleMode(set.first),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: _rawMode
              ? Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    controller: _rawTextCtrl,
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13.5,
                      height: 1.5,
                    ),
                    decoration: const InputDecoration(
                      hintText: '# 每行一个 KEY=VALUE\nPORT=8080\nTZ=Asia/Shanghai',
                      alignLabelWithHint: true,
                    ),
                    onChanged: (raw) {
                      widget.onChanged(parseDotEnvText(raw, widget.items));
                    },
                  ),
                )
              : widget.items.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.tune_rounded,
                                size: 42, color: scheme.outline),
                            const SizedBox(height: 10),
                            const Text('还没有环境变量'),
                            const SizedBox(height: 4),
                            Text(
                              '点击「扫描 \${VAR}」可自动从 YAML 中提取所有变量占位符，或切换「文本」直接粘贴 .env',
                              style: Theme.of(context).textTheme.bodySmall,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
                      itemCount: widget.items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = widget.items[index];
                        final rule = item.rule;
                        final isSecret = item.looksSensitive;
                        final isRevealed = _revealedIndexes.contains(index);
                        final isDisabled = rule?.isDisabled ?? false;

                        return Card(
                          key: ValueKey('env_row_$index'),
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(12, 10, 8, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: TextFormField(
                                        initialValue: item.name,
                                        enabled: !isDisabled,
                                        style: const TextStyle(
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5,
                                        ),
                                        decoration: InputDecoration(
                                          isDense: true,
                                          labelText: (rule?.isRequired ?? false)
                                              ? '变量名 (必填) *'
                                              : '变量名 (KEY)',
                                          hintText: '如：HTTP_PORT',
                                        ),
                                        onChanged: (v) => _updateItem(
                                          index,
                                          item.copyWith(name: v.trim()),
                                        ),
                                      ),
                                    ),
                                    if (!isDisabled)
                                      IconButton(
                                        tooltip: '删除变量',
                                        onPressed: () => _removeItem(index),
                                        icon: Icon(
                                          Icons.delete_outline,
                                          size: 20,
                                          color: scheme.error,
                                        ),
                                      ),
                                  ],
                                ),
                                if (item.displayLabel != item.name &&
                                    item.displayLabel.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    item.displayLabel,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall
                                        ?.copyWith(
                                          color: scheme.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                                const SizedBox(height: 8),
                                if (rule != null &&
                                    rule.isSelect &&
                                    rule.option.isNotEmpty)
                                  DropdownButtonFormField<String>(
                                    initialValue: rule.option.any(
                                            (o) => o.value == item.value)
                                        ? item.value
                                        : null,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      labelText: '选择变量值',
                                    ),
                                    items: rule.option
                                        .map(
                                          (opt) => DropdownMenuItem(
                                            value: opt.value,
                                            child: Text(opt.name),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: isDisabled
                                        ? null
                                        : (v) => _updateItem(
                                              index,
                                              item.copyWith(value: v ?? ''),
                                            ),
                                  )
                                else
                                  TextFormField(
                                    initialValue: item.value,
                                    enabled: !isDisabled,
                                    obscureText: isSecret && !isRevealed,
                                    keyboardType: (rule?.isNumber ?? false)
                                        ? TextInputType.number
                                        : TextInputType.text,
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 13.5,
                                    ),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      labelText: '变量值 (VALUE)',
                                      hintText: '输入值',
                                      suffixIcon: isSecret
                                          ? IconButton(
                                              onPressed: () {
                                                setState(() {
                                                  if (isRevealed) {
                                                    _revealedIndexes
                                                        .remove(index);
                                                  } else {
                                                    _revealedIndexes.add(index);
                                                  }
                                                });
                                              },
                                              icon: Icon(
                                                isRevealed
                                                    ? Icons
                                                        .visibility_off_outlined
                                                    : Icons.visibility_outlined,
                                                size: 18,
                                              ),
                                            )
                                          : null,
                                    ),
                                    onChanged: (v) => _updateItem(
                                      index,
                                      item.copyWith(value: v),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}
