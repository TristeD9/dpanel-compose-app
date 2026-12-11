import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/models/server_profile.dart';
import '../../core/network/api_exception.dart';
import '../../core/providers/app_providers.dart';

class ServerConnectPage extends ConsumerStatefulWidget {
  const ServerConnectPage({super.key, this.existing});

  final ServerProfile? existing;

  @override
  ConsumerState<ServerConnectPage> createState() => _ServerConnectPageState();
}

class _ServerConnectPageState extends ConsumerState<ServerConnectPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _urlCtrl;
  late final TextEditingController _userCtrl;
  late final TextEditingController _passCtrl;
  late final TextEditingController _entranceCtrl;
  final _twoFaCtrl = TextEditingController();

  String? _editingServerId;
  bool _obscurePassword = true;
  bool _allowSelfSigned = true;
  bool _showAdvanced = false;
  bool _showTwoFaField = false;
  bool _submitting = false;
  String? _errorText;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _editingServerId = e?.id;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _urlCtrl = TextEditingController(text: e?.baseUrl ?? '');
    _userCtrl = TextEditingController(text: e?.username ?? 'admin');
    _passCtrl = TextEditingController(text: e?.password ?? '');
    _entranceCtrl = TextEditingController(text: e?.entrance ?? '');
    _allowSelfSigned = e?.allowSelfSignedCert ?? true;
    _showAdvanced = (e?.entrance.isNotEmpty ?? false);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _urlCtrl.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _entranceCtrl.dispose();
    _twoFaCtrl.dispose();
    super.dispose();
  }

  void _prefillFromSaved(ServerProfile server) {
    setState(() {
      _editingServerId = server.id;
      _nameCtrl.text = server.name;
      _urlCtrl.text = server.baseUrl;
      _userCtrl.text = server.username;
      _passCtrl.text = server.password;
      _entranceCtrl.text = server.entrance;
      _allowSelfSigned = server.allowSelfSignedCert;
      _showAdvanced = server.entrance.isNotEmpty;
      _errorText = null;
    });
  }

  String _normalizeUrlInput(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return 'http://$trimmed';
    }
    return trimmed;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _submitting = true;
      _errorText = null;
    });

    final normalizedUrl = _normalizeUrlInput(_urlCtrl.text);
    _urlCtrl.text = normalizedUrl;
    final uri = Uri.tryParse(normalizedUrl);
    final autoName = _nameCtrl.text.trim().isNotEmpty
        ? _nameCtrl.text.trim()
        : (uri?.host.isNotEmpty == true ? uri!.host : 'DPanel');

    final draft = ServerProfile(
      id: _editingServerId ?? DateTime.now().millisecondsSinceEpoch.toString(),
      name: autoName,
      baseUrl: normalizedUrl,
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
      entrance: _entranceCtrl.text.trim(),
      allowSelfSignedCert: _allowSelfSigned,
    );

    try {
      await ref
          .read(serverSessionProvider.notifier)
          .saveAndConnectServer(draft, twoFaCode: _twoFaCtrl.text.trim());
      if (!mounted) return;
      if (context.canPop()) {
        context.pop(true);
      } else {
        context.go('/compose');
      }
    } on DpanelApiException catch (e) {
      setState(() {
        _errorText = e.message;
        if (e.requiresTwoFa || e.isTwoFaInvalid) {
          _showTwoFaField = true;
        }
      });
    } catch (e) {
      setState(() {
        _errorText = e.toString();
      });
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final session = ref.watch(serverSessionProvider);
    final canPop = context.canPop();

    final canvasColor =
        isDark ? const Color(0xFF0B0D12) : const Color(0xFFF5F6F8);
    final cardColor =
        isDark ? const Color(0xFF13161F) : const Color(0xFFFFFFFF);
    final borderColor =
        isDark ? const Color(0xFF222736) : const Color(0xFFE5E7EB);
    final mutedText =
        isDark ? const Color(0xFF8B94A8) : const Color(0xFF64748B);
    final primaryText =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF0F172A);
    final ctaBg =
        isDark ? const Color(0xFFF8FAFC) : const Color(0xFF111827);
    final ctaFg =
        isDark ? const Color(0xFF0B0D12) : const Color(0xFFFFFFFF);

    return Scaffold(
      backgroundColor: canvasColor,
      appBar: canPop
          ? AppBar(
              backgroundColor: canvasColor,
              title: Text(_isEditing ? '编辑服务器' : '添加服务器'),
            )
          : null,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(22, canPop ? 8 : 36, 22, 28),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!canPop) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _DComposeMark(isDark: isDark),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'DCompose',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.6,
                                color: primaryText,
                                height: 1.15,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '登录你的 DPanel 实例',
                              style: TextStyle(
                                fontSize: 13.5,
                                color: mutedText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                ],

                // Quick-pick saved servers when returning to login after logout
                if (!canPop && session.servers.isNotEmpty) ...[
                  _SectionCaption(label: '已保存实例', color: mutedText),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: session.servers.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final s = session.servers[index];
                        final selected = _editingServerId == s.id;
                        return InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _prefillFromSaved(s),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: selected
                                  ? (isDark
                                      ? const Color(0xFF1F2636)
                                      : const Color(0xFF111827))
                                  : cardColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: selected ? Colors.transparent : borderColor,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 7,
                                  color: selected
                                      ? const Color(0xFF34D399)
                                      : mutedText,
                                ),
                                const SizedBox(width: 7),
                                Text(
                                  s.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: selected
                                        ? Colors.white
                                        : primaryText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // Group 1: Server endpoint
                _SectionCaption(label: '服务器', color: mutedText),
                const SizedBox(height: 8),
                _InsetGroupCard(
                  backgroundColor: cardColor,
                  borderColor: borderColor,
                  children: [
                    _InlineFormRow(
                      label: '地址',
                      labelColor: mutedText,
                      child: TextFormField(
                        controller: _urlCtrl,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontFamily: 'monospace',
                          color: primaryText,
                        ),
                        decoration: _borderlessDecoration(
                          '192.168.1.10:8807',
                          mutedText,
                        ),
                        validator: (v) {
                          final value = _normalizeUrlInput(v ?? '');
                          if (value.isEmpty) return '请输入服务器地址';
                          final uri = Uri.tryParse(value);
                          if (uri == null || uri.host.isEmpty) {
                            return '地址格式不正确';
                          }
                          return null;
                        },
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: borderColor, indent: 16),
                    _InlineFormRow(
                      label: '备注',
                      labelColor: mutedText,
                      child: TextFormField(
                        controller: _nameCtrl,
                        textInputAction: TextInputAction.next,
                        style: TextStyle(fontSize: 14.5, color: primaryText),
                        decoration: _borderlessDecoration(
                          '选填，如 家里 NAS',
                          mutedText,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 18),

                // Group 2: Credentials
                _SectionCaption(label: '账号密码', color: mutedText),
                const SizedBox(height: 8),
                _InsetGroupCard(
                  backgroundColor: cardColor,
                  borderColor: borderColor,
                  children: [
                    _InlineFormRow(
                      label: '账号',
                      labelColor: mutedText,
                      child: TextFormField(
                        controller: _userCtrl,
                        textInputAction: TextInputAction.next,
                        autocorrect: false,
                        style: TextStyle(fontSize: 14.5, color: primaryText),
                        decoration: _borderlessDecoration('管理员用户名', mutedText),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? '请输入账号' : null,
                      ),
                    ),
                    Divider(height: 1, thickness: 1, color: borderColor, indent: 16),
                    _InlineFormRow(
                      label: '密码',
                      labelColor: mutedText,
                      trailing: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Icon(
                            _obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                            size: 19,
                            color: mutedText,
                          ),
                        ),
                      ),
                      child: TextFormField(
                        controller: _passCtrl,
                        obscureText: _obscurePassword,
                        textInputAction: _showTwoFaField
                            ? TextInputAction.next
                            : TextInputAction.done,
                        onFieldSubmitted: (_) {
                          if (!_showTwoFaField) _submit();
                        },
                        style: TextStyle(fontSize: 14.5, color: primaryText),
                        decoration: _borderlessDecoration('登录密码', mutedText),
                        validator: (v) =>
                            (v == null || v.isEmpty) ? '请输入密码' : null,
                      ),
                    ),
                    if (_showTwoFaField) ...[
                      Divider(
                        height: 1,
                        thickness: 1,
                        color: borderColor,
                        indent: 16,
                      ),
                      _InlineFormRow(
                        label: '2FA',
                        labelColor: mutedText,
                        child: TextFormField(
                          controller: _twoFaCtrl,
                          keyboardType: TextInputType.number,
                          maxLength: 6,
                          style: TextStyle(
                            fontSize: 15,
                            fontFamily: 'monospace',
                            letterSpacing: 3,
                            color: primaryText,
                          ),
                          decoration: _borderlessDecoration(
                            '6 位动态验证码',
                            mutedText,
                          ).copyWith(counterText: ''),
                        ),
                      ),
                    ],
                  ],
                ),

                const SizedBox(height: 12),

                // Quiet expandable advanced section
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() => _showAdvanced = !_showAdvanced),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        Text(
                          '高级连接选项',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: mutedText,
                          ),
                        ),
                        const Spacer(),
                        if (_entranceCtrl.text.trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: Text(
                              '已设安全入口',
                              style: TextStyle(fontSize: 12, color: mutedText),
                            ),
                          ),
                        Icon(
                          _showAdvanced
                              ? Icons.keyboard_arrow_up_rounded
                              : Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: mutedText,
                        ),
                      ],
                    ),
                  ),
                ),

                AnimatedCrossFade(
                  duration: const Duration(milliseconds: 180),
                  crossFadeState: _showAdvanced
                      ? CrossFadeState.showSecond
                      : CrossFadeState.showFirst,
                  firstChild: const SizedBox.shrink(),
                  secondChild: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: _InsetGroupCard(
                      backgroundColor: cardColor,
                      borderColor: borderColor,
                      children: [
                        _InlineFormRow(
                          label: '入口',
                          labelColor: mutedText,
                          child: TextFormField(
                            controller: _entranceCtrl,
                            autocorrect: false,
                            style: TextStyle(
                              fontSize: 14,
                              fontFamily: 'monospace',
                              color: primaryText,
                            ),
                            decoration: _borderlessDecoration(
                              '安全入口路径（未开启请留空）',
                              mutedText,
                            ),
                          ),
                        ),
                        Divider(
                          height: 1,
                          thickness: 1,
                          color: borderColor,
                          indent: 16,
                        ),
                        SwitchListTile.adaptive(
                          dense: true,
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 16),
                          title: Text(
                            '信任自签名 HTTPS 证书',
                            style: TextStyle(fontSize: 14, color: primaryText),
                          ),
                          value: _allowSelfSigned,
                          onChanged: (v) =>
                              setState(() => _allowSelfSigned = v),
                        ),
                        if (!_showTwoFaField) ...[
                          Divider(
                            height: 1,
                            thickness: 1,
                            color: borderColor,
                            indent: 16,
                          ),
                          SwitchListTile.adaptive(
                            dense: true,
                            contentPadding:
                                const EdgeInsets.symmetric(horizontal: 16),
                            title: Text(
                              '提前输入 2FA 动态码',
                              style:
                                  TextStyle(fontSize: 14, color: primaryText),
                            ),
                            value: _showTwoFaField,
                            onChanged: (v) =>
                                setState(() => _showTwoFaField = v),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                if (_errorText != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 11,
                    ),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF2B1519)
                          : const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isDark
                            ? const Color(0xFF5C242B)
                            : const Color(0xFFFECACA),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: isDark
                              ? const Color(0xFFFCA5A5)
                              : const Color(0xFFDC2626),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            _errorText!,
                            style: TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: isDark
                                  ? const Color(0xFFFECACA)
                                  : const Color(0xFF991B1B),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 24),

                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: _submitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      elevation: 0,
                      backgroundColor: ctaBg,
                      foregroundColor: ctaFg,
                      disabledBackgroundColor: ctaBg.withValues(alpha: 0.55),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(13),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.1,
                      ),
                    ),
                    child: _submitting
                        ? SizedBox(
                            width: 19,
                            height: 19,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: ctaFg,
                            ),
                          )
                        : Text(_isEditing ? '保存并重新连接' : '登录并连接'),
                  ),
                ),

                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 13, color: mutedText),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        '凭据仅经本机 Keystore 加密保存',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11.5, color: mutedText),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  InputDecoration _borderlessDecoration(String hint, Color hintColor) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: hintColor.withValues(alpha: 0.65),
        fontSize: 14,
        fontFamily: null,
      ),
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      errorBorder: InputBorder.none,
      focusedErrorBorder: InputBorder.none,
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 14),
    );
  }
}

class _SectionCaption extends StatelessWidget {
  const _SectionCaption({required this.label, required this.color});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: color,
          letterSpacing: 0.2,
        ),
      ),
    );
  }
}

class _InsetGroupCard extends StatelessWidget {
  const _InsetGroupCard({
    required this.backgroundColor,
    required this.borderColor,
    required this.children,
  });

  final Color backgroundColor;
  final Color borderColor;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}

class _InlineFormRow extends StatelessWidget {
  const _InlineFormRow({
    required this.label,
    required this.labelColor,
    required this.child,
    this.trailing,
  });

  final String label;
  final Color labelColor;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: 54,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: labelColor,
              ),
            ),
          ),
          Expanded(child: child),
          ?trailing,
        ],
      ),
    );
  }
}

class _DComposeMark extends StatelessWidget {
  const _DComposeMark({required this.isDark});
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFFF8FAFC) : const Color(0xFF111827),
        borderRadius: BorderRadius.circular(13),
      ),
      child: CustomPaint(
        painter: _LayeredPlanesPainter(
          color: isDark ? const Color(0xFF0B0D12) : const Color(0xFFFFFFFF),
          accent: const Color(0xFF3B82F6),
        ),
      ),
    );
  }
}

class _LayeredPlanesPainter extends CustomPainter {
  const _LayeredPlanesPainter({required this.color, required this.accent});

  final Color color;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final topPaint = Paint()
      ..color = accent
      ..style = PaintingStyle.fill;
    final barPaint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.24, h * 0.24, w * 0.52, h * 0.13),
        const Radius.circular(3),
      ),
      topPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.24, h * 0.44, w * 0.52, h * 0.13),
        const Radius.circular(3),
      ),
      barPaint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.24, h * 0.64, w * 0.34, h * 0.13),
        const Radius.circular(3),
      ),
      barPaint..color = color.withValues(alpha: 0.65),
    );
  }

  @override
  bool shouldRepaint(covariant _LayeredPlanesPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.accent != accent;
}
