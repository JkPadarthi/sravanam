import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../scope.dart';
import '../strings.dart';
import '../theme.dart';
import 'auth_widgets.dart';
import 'verify_email_screen.dart';

/// Settings → Account: who you are, which phones are signed in, sign out
/// elsewhere or everywhere, change password, delete the account.
class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  List<DeviceSession>? _phones;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppScope.read(context);
    final s = context.s;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final phones = await state.api.sessions();
      if (mounted) setState(() => _phones = phones);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.friendlyIn(s));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<bool> _confirm({
    required String title,
    required String body,
    required String action,
    bool danger = false,
  }) async {
    final s = context.s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body, style: T.body(16, height: 1.5)),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s('cancel')),
          ),
          FilledButton(
            style: danger
                ? FilledButton.styleFrom(backgroundColor: const Color(0xFFB3261E))
                : null,
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    return ok == true;
  }

  void _snack(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _signOutPhone(DeviceSession phone) async {
    final s = context.s;
    final name = phone.deviceName.isEmpty ? s('unknownDevice') : phone.deviceName;
    final ok = await _confirm(
      title: fill(s('signOutPhoneTitle'), {'device': name}),
      body: s('signOutPhoneBody'),
      action: s('signOutPhone'),
    );
    if (!ok || !mounted) return;
    try {
      await AppScope.read(context).api.signOutDevice(phone.id);
      if (!mounted) return;
      setState(() => _phones = _phones?.where((p) => p.id != phone.id).toList());
      _snack(s('signOutPhoneDone'));
    } on ApiException catch (e) {
      if (mounted) _snack(e.friendlyIn(s));
    }
  }

  Future<void> _signOutAll() async {
    final s = context.s;
    final ok = await _confirm(title: s('signOutAll'), body: s('signOutAllBody'), action: s('signOutAll'));
    if (!ok || !mounted) return;
    final state = AppScope.read(context);
    try {
      await state.signOutEverywhere();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      if (mounted) _snack(e.friendlyIn(s));
    }
  }

  Future<void> _deleteAccount() async {
    final s = context.s;
    final ok = await _confirm(
      title: s('deleteAccount'),
      body: s('deleteAccountBody'),
      action: s('deleteAccountConfirm'),
      danger: true,
    );
    if (!ok || !mounted) return;
    final state = AppScope.read(context);
    try {
      await state.deleteAccount();
      if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    } on ApiException catch (e) {
      if (mounted) _snack(e.friendlyIn(s));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final p = Pal.of(context);
    final s = context.s;
    final user = state.user;

    return Scaffold(
      appBar: AppBar(title: Text(s('accountTitle'), style: T.display(19, color: p.ink, wght: 640))),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
          children: [
            // ------------------------------------------------- who you are
            Text(user?.name ?? '', style: T.display(24, color: p.ink, wght: 650)),
            const SizedBox(height: 4),
            Text(user?.email ?? '', style: T.body(16, color: p.ink2)),
            if (state.needsVerification) ...[
              const SizedBox(height: 12),
              _VerifyRow(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<bool>(builder: (_) => const VerifyEmailScreen()),
                ),
              ),
            ],

            // ------------------------------------------ phones signed in
            const SizedBox(height: 28),
            _Heading(s('phonesSignedIn')),
            if (_loading && _phones == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              ErrorNote(_error!)
            else
              for (final phone in _phones ?? const <DeviceSession>[])
                _PhoneRow(phone: phone, onSignOut: () => _signOutPhone(phone)),

            const SizedBox(height: 16),
            _WideButton(icon: Icons.devices_other, label: s('signOutAll'), onPressed: _signOutAll),

            // ------------------------------------------------- password
            const SizedBox(height: 28),
            _Heading(s('password')),
            _WideButton(
              icon: Icons.password,
              label: s('changePassword'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const ChangePasswordScreen()),
              ),
            ),

            // -------------------------------------------------- delete
            const SizedBox(height: 28),
            _WideButton(
              icon: Icons.person_remove_outlined,
              label: s('deleteAccount'),
              onPressed: _deleteAccount,
              danger: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Semantics(
      header: true,
      child: Text(text, style: T.display(18, color: Pal.of(context).ink, wght: 620)),
    ),
  );
}

class _WideButton extends StatelessWidget {
  const _WideButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final color = danger ? const Color(0xFFB3261E) : null;
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          foregroundColor: color,
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        ),
        onPressed: onPressed,
        icon: Icon(icon, size: 22),
        label: Text(label, style: T.body(16.5, wght: 560)),
      ),
    );
  }
}

class _VerifyRow extends StatelessWidget {
  const _VerifyRow({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Material(
      color: p.accentSoft,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Icon(Icons.mark_email_unread_outlined, color: p.accentText),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(context.s('verifyBanner'), style: T.body(15.5, color: p.ink, wght: 560)),
                ),
                Icon(Icons.chevron_right, color: p.ink3),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PhoneRow extends StatelessWidget {
  const _PhoneRow({required this.phone, required this.onSignOut});

  final DeviceSession phone;
  final VoidCallback onSignOut;

  static String _when(DateTime? t) {
    if (t == null) return '';
    final local = t.toLocal();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    if (local.year == now.year && local.month == now.month && local.day == now.day) {
      return '${two(local.hour)}:${two(local.minute)}';
    }
    return '${local.day}/${local.month}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    final name = phone.deviceName.isEmpty ? s('unknownDevice') : phone.deviceName;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: phone.current ? p.accent : p.line),
      ),
      child: Row(
        children: [
          Icon(Icons.smartphone, size: 26, color: phone.current ? p.accentText : p.ink2),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: T.body(16.5, color: p.ink, wght: 600)),
                const SizedBox(height: 2),
                Text(
                  phone.current
                      ? s('thisPhone')
                      : fill(s('lastUsed'), {'when': _when(phone.lastUsedAt)}),
                  style: T.body(14, color: phone.current ? p.accentText : p.ink3),
                ),
              ],
            ),
          ),
          if (!phone.current)
            FilledButton.tonal(
              style: FilledButton.styleFrom(minimumSize: const Size(96, 48)),
              onPressed: onSignOut,
              child: Text(s('signOutPhone'), style: T.body(15, wght: 600)),
            ),
        ],
      ),
    );
  }
}

/// Current + new password, each with show/hide. The server signs out every
/// other phone; this one stays signed in.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final state = AppScope.read(context);
    final s = context.s;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await state.changePassword(current: _current.text, next: _next.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('passwordChanged'))));
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.friendlyIn(s));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    return Scaffold(
      appBar: AppBar(title: Text(s('changePassword'), style: T.display(19, color: p.ink, wght: 640))),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: AutofillGroup(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
              children: [
                PasswordField(
                  controller: _current,
                  label: s('currentPassword'),
                  validator: (v) => (v ?? '').isEmpty ? s('emptyField') : null,
                ),
                const SizedBox(height: 14),
                PasswordField(
                  controller: _next,
                  label: s('newPassword'),
                  helper: s('passwordHint'),
                  autofillHints: const [AutofillHints.newPassword],
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _save(),
                  validator: (v) {
                    final value = v ?? '';
                    if (value.isEmpty) return s('emptyField');
                    if (value.length < 8) return s('shortPassword');
                    return null;
                  },
                ),
                if (_error != null) ...[const SizedBox(height: 14), ErrorNote(_error!)],
                const SizedBox(height: 22),
                BigButton(label: s('savePassword'), busy: _busy, onPressed: _save),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
