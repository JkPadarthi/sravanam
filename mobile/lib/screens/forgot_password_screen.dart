import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../scope.dart';
import '../strings.dart';
import '../theme.dart';
import 'auth_widgets.dart';

/// "Forgot password?" → one email field → "Check your email for a link".
///
/// The same message whether or not the address has an account (the server
/// answers identically). The reset itself happens on the web page the mail
/// links to; nothing more happens in the app.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, this.initialEmail = ''});

  final String initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final TextEditingController _email = TextEditingController(text: widget.initialEmail);
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  bool _sent = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final s = context.s;
    final api = AppScope.read(context).api;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await api.requestPasswordReset(_email.text);
      if (mounted) setState(() => _sent = true);
    } on ApiException catch (e) {
      // Only "could not ask" is an error (offline, too many tries). Whether
      // the address exists is never shown.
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
      appBar: AppBar(title: Text(s('forgotTitle'), style: T.display(19, color: p.ink, wght: 640))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          children: [
            if (_sent) ...[
              Icon(Icons.mark_email_read_outlined, size: 56, color: p.accentText),
              const SizedBox(height: 18),
              Text(s('forgotSent'), style: T.display(24, color: p.ink, wght: 650, height: 1.2)),
              const SizedBox(height: 12),
              Text(s('forgotSentBody'), style: T.body(16, color: p.ink2, height: 1.5)),
              const SizedBox(height: 28),
              BigButton(label: s('backToSignIn'), onPressed: () => Navigator.of(context).pop()),
            ] else ...[
              Text(s('forgotLede'), style: T.body(17, color: p.ink, height: 1.5)),
              const SizedBox(height: 20),
              Form(
                key: _formKey,
                child: TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  autofocus: widget.initialEmail.isEmpty,
                  autofillHints: const [AutofillHints.email],
                  textInputAction: TextInputAction.send,
                  onFieldSubmitted: (_) => _send(),
                  style: T.body(17),
                  decoration: InputDecoration(
                    labelText: s('email'),
                    prefixIcon: const Icon(Icons.alternate_email, size: 22),
                  ),
                  validator: (v) {
                    final value = (v ?? '').trim();
                    if (value.isEmpty) return s('emptyField');
                    if (!looksLikeEmail(value)) return s('badEmail');
                    return null;
                  },
                ),
              ),
              if (_error != null) ...[const SizedBox(height: 14), ErrorNote(_error!)],
              const SizedBox(height: 22),
              BigButton(label: s('forgotSend'), busy: _busy, onPressed: _send),
            ],
          ],
        ),
      ),
    );
  }
}
