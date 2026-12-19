import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api.dart';
import '../scope.dart';
import '../strings.dart';
import '../theme.dart';
import 'auth_widgets.dart';

/// ONE screen: "We sent a 6-digit code to <email>", one big numeric field,
/// "Send again" after 60 s. Playback is not blocked by this screen — "Later"
/// always works; only the server can gate content.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({super.key});

  static const Duration cooldown = Duration(seconds: 60);

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _code = TextEditingController();
  Timer? _tick;
  int _wait = 0;
  bool _busy = false;
  String? _error;
  String? _info;

  @override
  void initState() {
    super.initState();
    _startCooldown();
    // A new account already got its code with the sign-up; anyone else (an
    // older account, a changed address) gets one when the screen first opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !AppScope.read(context).verifyCodeSent) _send(quiet: true);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _code.dispose();
    super.dispose();
  }

  /// "Send again" waits 60 s after every send, so a tap cannot flood the
  /// mailbox (the server rate-limits too).
  void _startCooldown() {
    _tick?.cancel();
    _wait = VerifyEmailScreen.cooldown.inSeconds;
    _tick = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      setState(() => _wait = _wait > 0 ? _wait - 1 : 0);
      if (_wait == 0) t.cancel();
    });
  }

  void setStateIfMounted(VoidCallback fn) {
    if (mounted) setState(fn);
  }

  Future<void> _send({bool quiet = false}) async {
    final state = AppScope.read(context);
    final s = context.s;
    final email = state.user?.email ?? '';
    if (email.isEmpty) return;
    try {
      await state.api.requestVerificationCode(email);
      state.verifyCodeSent = true;
      setStateIfMounted(() {
        if (!quiet) _info = s('verifyResent');
        _startCooldown();
      });
    } on ApiException catch (e) {
      setStateIfMounted(() => _error = e.friendlyIn(s));
    }
  }

  Future<void> _confirm() async {
    final code = _code.text.trim();
    if (code.length != 6) return;
    final state = AppScope.read(context);
    final s = context.s;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      await state.api.confirmVerificationCode(state.user?.email ?? '', code);
      await state.markVerified();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s('verifyDone'))));
      Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      setStateIfMounted(() {
        _error = e.friendlyIn(s);
        _code.clear();
      });
    } finally {
      setStateIfMounted(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    final s = context.s;
    final email = AppScope.of(context).user?.email ?? '';
    return Scaffold(
      appBar: AppBar(
        title: Text(s('verifyTitle'), style: T.display(19, color: p.ink, wght: 640)),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(s('verifyLater'), style: T.body(16, wght: 560)),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 32),
          children: [
            Icon(Icons.mark_email_unread_outlined, size: 56, color: p.accentText),
            const SizedBox(height: 18),
            Text(
              fill(s('verifySent'), {'email': email}),
              style: T.display(22, color: p.ink, wght: 640, height: 1.25),
            ),
            const SizedBox(height: 24),
            AutofillGroup(
              child: TextField(
                controller: _code,
                autofocus: true,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                textAlign: TextAlign.center,
                style: T.num(34, color: p.ink).copyWith(letterSpacing: 10),
                decoration: InputDecoration(
                  labelText: s('verifyCode'),
                  counterText: '',
                  contentPadding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
                ),
                onChanged: (v) {
                  // Six digits is the whole answer: no extra tap needed.
                  if (v.length == 6 && !_busy) _confirm();
                },
                onSubmitted: (_) => _confirm(),
              ),
            ),
            if (_error != null) ...[const SizedBox(height: 14), ErrorNote(_error!)],
            if (_info != null && _error == null) ...[const SizedBox(height: 14), InfoNote(_info!)],
            const SizedBox(height: 22),
            BigButton(label: s('verifyConfirm'), busy: _busy, onPressed: _confirm),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _wait > 0 || _busy ? null : () => _send(),
                child: Text(
                  _wait > 0 ? fill(s('verifyResendIn'), {'n': '$_wait'}) : s('verifyResend'),
                  style: T.body(16, wght: 560),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
