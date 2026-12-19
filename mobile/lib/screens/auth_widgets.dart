import 'package:material_ui/material_ui.dart';

import '../strings.dart';
import '../theme.dart';

/// One sentence, one icon, in the warning colour. Never a raw exception.
class ErrorNote extends StatelessWidget {
  const ErrorNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: p.over.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.over.withValues(alpha: 0.3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.error_outline, size: 20, color: p.over),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: T.body(15, color: p.ink, height: 1.45))),
          ],
        ),
      ),
    );
  }
}

/// Calm confirmation, same shape as [ErrorNote].
class InfoNote extends StatelessWidget {
  const InfoNote(this.text, {super.key, this.icon = Icons.check_circle_outline});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final p = Pal.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          color: p.goodSoft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.good.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: p.good),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: T.body(15, color: p.ink, height: 1.45))),
          ],
        ),
      ),
    );
  }
}

/// A password field with a 48 dp show/hide toggle that says what it does.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.helper,
    this.validator,
    this.onSubmitted,
    this.textInputAction = TextInputAction.next,
    this.autofillHints = const [AutofillHints.password],
  });

  final TextEditingController controller;
  final String label;
  final String? helper;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction textInputAction;
  final Iterable<String> autofillHints;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _obscure = true;

  @override
  Widget build(BuildContext context) {
    final s = context.s;
    return TextFormField(
      controller: widget.controller,
      obscureText: _obscure,
      autocorrect: false,
      enableSuggestions: false,
      textInputAction: widget.textInputAction,
      autofillHints: widget.autofillHints,
      onFieldSubmitted: widget.onSubmitted,
      style: T.body(17),
      decoration: InputDecoration(
        labelText: widget.label,
        helperText: widget.helper,
        prefixIcon: const Icon(Icons.lock_outline, size: 22),
        suffixIcon: IconButton(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          tooltip: _obscure ? s('showPassword') : s('hidePassword'),
          onPressed: () => setState(() => _obscure = !_obscure),
          icon: Icon(
            _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
            size: 22,
          ),
        ),
      ),
      validator: widget.validator,
    );
  }
}

/// The full-width primary action every auth screen ends with.
class BigButton extends StatelessWidget {
  const BigButton({super.key, required this.label, required this.onPressed, this.busy = false});

  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.4, color: Color(0xFF1C1405)),
              )
            : Text(label, style: T.body(17, wght: 600), textAlign: TextAlign.center),
      ),
    );
  }
}

/// `{key}` placeholders, because word order differs between the languages.
String fill(String template, Map<String, String> values) {
  var out = template;
  values.forEach((k, v) => out = out.replaceAll('{$k}', v));
  return out;
}

bool looksLikeEmail(String value) {
  final v = value.trim();
  final at = v.indexOf('@');
  return at > 0 && v.indexOf('.', at) > at + 1 && !v.endsWith('.');
}
