import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../config.dart';
import '../scope.dart';
import '../strings.dart';
import '../theme.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  bool _register = false;
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final s = context.s;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    final state = AppScope.read(context);
    try {
      if (_register) {
        await state.register(
          name: _name.text,
          email: _email.text,
          password: _password.text,
        );
      } else {
        await state.signIn(email: _email.text, password: _password.text);
      }
      // The app root swaps to the signed-in shell on the state change.
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.status == 0 ? e.friendly : e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    if (_error == null && !state.signedIn) setState(() => _error = s('signInFailed'));
  }

  Future<void> _editServer() async {
    final state = AppScope.read(context);
    final controller = TextEditingController(text: state.baseUrl);
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.s('server')),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(hintText: context.s('serverHint')),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(context.s('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: Text(context.s('save')),
          ),
        ],
      ),
    );
    if (result != null) {
      await state.setBaseUrl(result);
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    final state = AppScope.of(context);

    return Scaffold(
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.surface, p.bg, p.bg],
            stops: const [0, 0.42, 1],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            color: p.accent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            Config.brandMark,
                            style: T.display(20, color: p.accentInk, wght: 600),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          Config.appName,
                          style: T.display(24, color: p.ink, wght: 650),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                    Text(
                      s('tagline'),
                      style: T.display(27, color: p.ink, wght: 650, height: 1.18),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      s('lede'),
                      style: T.body(14.5, color: p.ink2, height: 1.5),
                    ),
                    const SizedBox(height: 24),

                    _Tabs(
                      register: _register,
                      onChanged: (v) => setState(() {
                        _register = v;
                        _error = null;
                      }),
                    ),
                    const SizedBox(height: 18),

                    Form(
                      key: _formKey,
                      child: Column(
                        children: [
                          if (_register) ...[
                            TextFormField(
                              controller: _name,
                              textInputAction: TextInputAction.next,
                              textCapitalization: TextCapitalization.words,
                              decoration: InputDecoration(
                                labelText: s('name'),
                                prefixIcon: const Icon(Icons.person_outline, size: 20),
                              ),
                              validator: (v) =>
                                  (v ?? '').trim().isEmpty ? s('emptyField') : null,
                            ),
                            const SizedBox(height: 12),
                          ],
                          TextFormField(
                            controller: _email,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            decoration: InputDecoration(
                              labelText: s('email'),
                              prefixIcon: const Icon(Icons.alternate_email, size: 20),
                            ),
                            validator: (v) {
                              final value = (v ?? '').trim();
                              if (value.isEmpty) return s('emptyField');
                              if (!value.contains('@') || !value.contains('.')) {
                                return s('badEmail');
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _password,
                            obscureText: _obscure,
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _submit(),
                            decoration: InputDecoration(
                              labelText: s('password'),
                              prefixIcon: const Icon(Icons.lock_outline, size: 20),
                              helperText: _register ? s('passwordHint') : null,
                              suffixIcon: IconButton(
                                onPressed: () => setState(() => _obscure = !_obscure),
                                icon: Icon(
                                  _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                                  size: 20,
                                ),
                              ),
                            ),
                            validator: (v) {
                              final value = v ?? '';
                              if (value.isEmpty) return s('emptyField');
                              if (_register && value.length < 8) return s('shortPassword');
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),

                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(13),
                        decoration: BoxDecoration(
                          color: p.over.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: p.over.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.error_outline, size: 17, color: p.over),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                _error!,
                                style: T.body(13, color: p.ink, height: 1.45),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Color(0xFF1C1405),
                                ),
                              )
                            : Text(_register ? s('createCta') : s('signIn')),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Center(
                      child: TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                _register = !_register;
                                _error = null;
                              }),
                        child: Text(_register ? s('haveAccount') : s('noAccount')),
                      ),
                    ),

                    const SizedBox(height: 10),
                    Center(
                      child: Text(
                        s('freeNote'),
                        textAlign: TextAlign.center,
                        style: T.body(11.5, color: p.ink3, height: 1.5),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Center(
                      child: TextButton.icon(
                        onPressed: _editServer,
                        icon: Icon(Icons.dns_outlined, size: 16, color: p.ink3),
                        label: Text(
                          state.baseUrl.replaceFirst(RegExp(r'^https?://'), ''),
                          style: T.body(12, color: p.ink3),
                        ),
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
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.register, required this.onChanged});

  final bool register;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.surface2,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: p.line),
      ),
      child: Row(
        children: [
          for (final (label, value) in [(s('signIn'), false), (s('createAccount'), true)])
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(value),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: register == value ? p.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    label,
                    style: T.body(
                      13.5,
                      color: register == value ? p.accentInk : p.ink2,
                      wght: 580,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
