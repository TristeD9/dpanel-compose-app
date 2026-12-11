import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:re_editor/re_editor.dart';

import '../../core/models/compose_models.dart';
import '../../core/providers/app_providers.dart';
import '../compose/clipboard_sniffer.dart';
import '../logs/deploy_progress_sheet.dart';
import 'env_form_editor.dart';
import 'yaml_code_editor.dart';
import 'yaml_env_utils.dart';

class ComposeEditorPage extends ConsumerStatefulWidget {
  const ComposeEditorPage({
    super.key,
    this.editDetail,
    this.clipboardCandidate,
    this.initialName,
    this.initialTitle,
    this.initialYaml,
    this.openRemoteImport = false,
    this.initialTab = 0,
  });

  final ComposeDetailResponse? editDetail;
  final ClipboardComposeCandidate? clipboardCandidate;
  final String? initialName;
  final String? initialTitle;
  final String? initialYaml;
  final bool openRemoteImport;
  final int initialTab;

  @override
  ConsumerState<ComposeEditorPage> createState() => _ComposeEditorPageState();
}

class _ComposeEditorPageState extends ConsumerState<ComposeEditorPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _titleCtrl;
  late final CodeLineEditingController _yamlCtrl;
  late final CodeLineEditingController _overrideCtrl;

  List<ComposeEnvItem> _envItems = const [];
  YamlValidationResult _validation = const YamlValidationResult(isValid: false);
  bool _metaExpanded = true;
  bool _saving = false;
  String _composeType = 'text';
  String _remoteUrl = '';

  bool get _isEditing => widget.editDetail != null;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );

    String initName = '';
    String initTitle = '';
    String initYaml = _defaultStarterYaml;
    String initOverride = '';
    List<ComposeEnvItem> initEnv = const [];

    if (widget.editDetail != null) {
      final d = widget.editDetail!;
      initName = d.detail.name;
      initTitle = d.detail.title;
      initYaml = d.yaml;
      initOverride = d.yamlOverride;
      initEnv = List<ComposeEnvItem>.from(d.detail.setting.environment);
      _composeType = d.detail.setting.type.isNotEmpty
          ? d.detail.setting.type
          : 'text';
      _remoteUrl = d.detail.setting.remoteUrl;
      _metaExpanded = false;
    } else if (widget.clipboardCandidate != null) {
      final c = widget.clipboardCandidate!;
      initName = c.suggestedName;
      if (c.kind == ClipboardComposeKind.yaml) {
        initYaml = c.rawContent;
        initEnv = extractEnvVarsFromYaml(initYaml, const []);
      } else {
        _remoteUrl = c.rawContent;
      }
    } else if (widget.initialYaml != null && widget.initialYaml!.isNotEmpty) {
      initName = widget.initialName ?? '';
      initTitle = widget.initialTitle ?? '';
      initYaml = widget.initialYaml!;
      initEnv = extractEnvVarsFromYaml(initYaml, const []);
    }

    _nameCtrl = TextEditingController(text: initName);
    _titleCtrl = TextEditingController(text: initTitle);
    _yamlCtrl = CodeLineEditingController.fromText(initYaml);
    _overrideCtrl = CodeLineEditingController.fromText(initOverride);
    _envItems = initEnv;
    _validation = validateComposeYaml(_yamlCtrl.text);

    _yamlCtrl.addListener(_onYamlChanged);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.clipboardCandidate != null &&
          widget.clipboardCandidate!.kind != ClipboardComposeKind.yaml) {
        _handleRemoteImport(
          initialUrl: widget.clipboardCandidate!.rawContent,
          isGit: widget.clipboardCandidate!.kind == ClipboardComposeKind.gitUrl,
        );
      } else if (widget.openRemoteImport) {
        _handleRemoteImport();
      }
    });
  }

  void _onYamlChanged() {
    final next = validateComposeYaml(_yamlCtrl.text);
    if (next.isValid != _validation.isValid ||
        next.errorMessage != _validation.errorMessage ||
        next.services.length != _validation.services.length) {
      setState(() => _validation = next);
    }
  }

  @override
  void dispose() {
    _yamlCtrl.removeListener(_onYamlChanged);
    _tabCtrl.dispose();
    _nameCtrl.dispose();
    _titleCtrl.dispose();
    _yamlCtrl.dispose();
    _overrideCtrl.dispose();
    super.dispose();
  }

  void _extractEnvVars() {
    final combined = '${_yamlCtrl.text}\n${_overrideCtrl.text}';
    final merged = extractEnvVarsFromYaml(combined, _envItems);
    final addedCount = merged.length - _envItems.length;
    setState(() => _envItems = merged);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          addedCount > 0
              ? '已提取 $addedCount 个新环境变量'
              : '未发现新的 \${VAR} 占位符',
        ),
      ),
    );
  }

  Future<void> _handleRemoteImport({
    String initialUrl = '',
    bool isGit = false,
  }) async {
    final urlCtrl = TextEditingController(text: initialUrl);
    var useGit = isGit;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('从 URL / Git 导入'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('YAML 链接')),
                  ButtonSegment(value: true, label: Text('Git 仓库')),
                ],
                selected: {useGit},
                onSelectionChanged: (s) =>
                    setDialogState(() => useGit = s.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: urlCtrl,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: useGit ? 'Git 仓库地址' : 'Raw YAML 地址',
                  hintText: useGit
                      ? 'https://github.com/user/repo.git'
                      : 'https://raw.githubusercontent.com/.../compose.yaml',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('拉取'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    final url = urlCtrl.text.trim();
    if (url.isEmpty) return;

    final api = ref.read(activeApiClientProvider);
    if (api == null) return;

    setState(() => _saving = true);
    try {
      if (useGit) {
        final name = _nameCtrl.text.trim().isNotEmpty
            ? ClipboardSniffer.sanitizeComposeName(_nameCtrl.text)
            : ClipboardSniffer.sanitizeComposeName(
                Uri.tryParse(url)?.pathSegments.lastOrNull?.replaceAll('.git', '') ??
                    'git-compose',
              );
        final createdId = await api.importFromGit(uri: url, name: name);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已从 Git 仓库导入项目：$name (ID: $createdId)')),
        );
        Navigator.pop(context, true);
      } else {
        final content = await api.getYamlFromUri(url);
        if (!mounted) return;
        _yamlCtrl.text = content;
        _remoteUrl = url;
        setState(() {
          _envItems = extractEnvVarsFromYaml(content, _envItems);
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已拉取远程 YAML 并自动提取变量')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('拉取失败: $e')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String? _validateBeforeSubmit() {
    final name = _nameCtrl.text.trim().toLowerCase();
    if (name.isEmpty) return '请填写 Compose 项目名称（小写字母/数字/-/_）';
    if (!RegExp(r'^[a-z0-9][a-z0-9_-]*$').hasMatch(name)) {
      return '项目名称仅支持小写字母、数字、- 和 _，且需以字母或数字开头';
    }
    final check = validateComposeYaml(_yamlCtrl.text);
    if (!check.isValid) {
      return check.errorMessage ?? 'YAML 语法校验未通过';
    }
    return null;
  }

  Future<void> _save({required bool andDeploy, DeployOptions? deployOpts}) async {
    final err = _validateBeforeSubmit();
    if (err != null) {
      setState(() => _metaExpanded = true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
      return;
    }

    final api = ref.read(activeApiClientProvider);
    if (api == null) return;

    final cleanEnv = _envItems
        .where((e) => e.name.trim().isNotEmpty)
        .map((e) => e.copyWith(name: e.name.trim()))
        .toList();

    setState(() => _saving = true);
    try {
      final created = await api.saveCompose(
        id: _isEditing ? widget.editDetail!.detail.apiId : '',
        name: _nameCtrl.text.trim().toLowerCase(),
        title: _titleCtrl.text.trim(),
        type: _composeType,
        yaml: _yamlCtrl.text,
        yamlOverride: _overrideCtrl.text,
        remoteUrl: _remoteUrl,
        environment: cleanEnv,
      );

      final targetId = created.id.isNotEmpty
          ? created.id
          : (_isEditing
              ? widget.editDetail!.detail.apiId
              : _nameCtrl.text.trim().toLowerCase());

      if (!andDeploy) {
        await api.syncComposeDir(id: targetId, backupId: created.backupId);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Compose 配置已保存')),
        );
        Navigator.pop(context, true);
        return;
      }

      if (!mounted) return;
      final opts = deployOpts ?? const DeployOptions();
      final ok = await showComposeProgressSheet(
        context,
        composeApiId: targetId,
        title: '保存并部署 · ${_nameCtrl.text.trim().toLowerCase()}',
        task: (log) async {
          await api.syncComposeDir(id: targetId, backupId: created.backupId);
          if (opts.panelPullImage) {
            await api.pullComposeImagesViaPanel(
              id: targetId,
              yamlText: _yamlCtrl.text,
              envItems: cleanEnv,
              deployServiceNames: opts.deployServiceNames,
              onLog: log,
            );
          }
          await api.deployCompose(
            id: targetId,
            backupId: created.backupId,
            environment: cleanEnv,
            deployServiceName: opts.deployServiceNames,
            createPath: opts.createPath,
            removeOrphans: opts.removeOrphans,
            pullImage: opts.pullImage,
            build: opts.build,
          );
        },
      );
      if (ok && mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fontSize = ref.watch(appSettingsProvider).editorFontSize;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑 Compose' : '新建 Compose'),
        actions: [
          IconButton(
            tooltip: '从 URL / Git 导入',
            onPressed: _saving ? null : () => _handleRemoteImport(),
            icon: const Icon(Icons.cloud_download_outlined),
          ),
        ],
        bottom: TabBar(
          controller: _tabCtrl,
          tabs: [
            const Tab(text: 'YAML'),
            Tab(text: '.env (${_envItems.length})'),
            const Tab(text: 'Override'),
          ],
        ),
      ),
      body: Column(
        children: [
          // Collapsible metadata bar
          Material(
            color: scheme.surfaceContainerLow,
            child: Column(
              children: [
                InkWell(
                  onTap: () => setState(() => _metaExpanded = !_metaExpanded),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.badge_outlined,
                          size: 16,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            _nameCtrl.text.trim().isEmpty
                                ? '项目标识（点击展开填写）'
                                : '${_nameCtrl.text.trim()}${_titleCtrl.text.trim().isNotEmpty ? ' · ${_titleCtrl.text.trim()}' : ''}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Icon(
                          _metaExpanded
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
                if (_metaExpanded)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
                    child: Row(
                      children: [
                        Expanded(
                          flex: 5,
                          child: TextField(
                            controller: _nameCtrl,
                            enabled: !_isEditing,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13.5,
                            ),
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: '项目名 (小写) *',
                              hintText: 'my-service',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 5,
                          child: TextField(
                            controller: _titleCtrl,
                            style: const TextStyle(fontSize: 13.5),
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: '中文备注（可选）',
                              hintText: '方便识别',
                            ),
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                YamlCodeEditor(
                  controller: _yamlCtrl,
                  fontSize: fontSize,
                  validation: _validation,
                ),
                EnvFormEditor(
                  items: _envItems,
                  onChanged: (next) => setState(() => _envItems = next),
                  onExtractFromYaml: _extractEnvVars,
                ),
                YamlCodeEditor(
                  controller: _overrideCtrl,
                  fontSize: fontSize,
                  showValidationBar: false,
                  hint: '# 可选：compose.override.yaml 覆盖配置...',
                ),
              ],
            ),
          ),
          // Sticky bottom submit bar
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
              decoration: BoxDecoration(
                color: scheme.surface,
                border: Border(
                  top: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.5),
                  ),
                ),
              ),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: _saving ? null : () => _save(andDeploy: false),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    child: const Text(
                      '仅保存',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saving ? null : () => _save(andDeploy: true),
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.rocket_launch_rounded, size: 18),
                      label: const Text(
                        '保存并部署',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    tooltip: '高级部署选项',
                    onPressed: _saving
                        ? null
                        : () async {
                            final opts = await showDeployOptionsSheet(
                              context,
                              availableServices: _validation.services,
                            );
                            if (opts != null) {
                              await _save(andDeploy: true, deployOpts: opts);
                            }
                          },
                    icon: const Icon(Icons.tune_rounded, size: 20),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const _defaultStarterYaml = '''services:
  app:
    image: nginx:alpine
    restart: unless-stopped
    ports:
      - "\${APP_PORT:-8080}:80"
''';
