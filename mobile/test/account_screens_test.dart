import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sravanam/api.dart';
import 'package:sravanam/app_state.dart';
import 'package:sravanam/models.dart';
import 'package:sravanam/scope.dart';
import 'package:sravanam/screens/account_screen.dart';
import 'package:sravanam/screens/forgot_password_screen.dart';
import 'package:sravanam/screens/verify_email_screen.dart';
import 'package:sravanam/strings.dart';
import 'package:sravanam/token_store.dart';

class Recorder {
  final List<String> calls = [];
  int resetStatus = 202;
  int confirmStatus = 200;

  late final MockClient client = MockClient((req) async {
    calls.add('${req.method} ${req.url.path}');
    switch ('${req.method} ${req.url.path}') {
      case 'POST /auth/reset/request':
        return http.Response('{"detail":"If that address has an account, a link is on its way."}', resetStatus);
      case 'POST /auth/verify/request':
        return http.Response('{"detail":"sent"}', 202);
      case 'POST /auth/verify/confirm':
        return confirmStatus == 200
            ? http.Response('{"ok":true,"email_verified":true}', 200)
            : http.Response(
                '{"detail":"That code is wrong or has expired.","code":"invalid_code"}', 400);
      case 'GET /auth/sessions':
        return http.Response(
          jsonEncode([
            {'id': 'a' * 32, 'device_name': 'Xiaomi Redmi Note 12', 'created_at': '2026-12-01T10:00:00Z',
             'last_used_at': '2026-12-19T08:00:00Z', 'current': true},
            {'id': 'b' * 32, 'device_name': 'Samsung SM-A515F', 'created_at': '2026-11-01T10:00:00Z',
             'last_used_at': '2026-12-10T08:00:00Z', 'current': false},
          ]),
          200,
        );
    }
    if (req.method == 'DELETE' && req.url.path.startsWith('/auth/sessions/')) {
      return http.Response('{"ok":true}', 200);
    }
    return http.Response('[]', 200);
  });
}

Future<AppState> _pump(WidgetTester tester, Recorder rec, Widget screen, {Lang lang = Lang.en}) async {
  SharedPreferences.setMockInitialValues({});
  final state = AppState(store: MemoryTokenStore(), api: Api(client: rec.client))
    ..user = const User(id: 1, name: 'Amma', email: 'amma@example.org', isAdmin: false, emailVerified: false)
    ..lang = lang;
  state.api.restorePair(TokenPair(
    access: 'a',
    refresh: 'r',
    accessExpiresAt: DateTime.now().add(const Duration(minutes: 10)),
  ));
  await tester.pumpWidget(MaterialApp(
    builder: (context, child) => AppScope(
      state: state,
      child: StringsProvider(lang: lang, child: child!),
    ),
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  // Not pumpAndSettle: the verification screen's 1 s cooldown tick would
  // "settle" only after the whole minute had run.
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump();
  return state;
}

Future<void> _teardown(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(const SizedBox.shrink());
  state.dispose();
  await tester.pump();
}

void main() {
  testWidgets('forgot password: always the same "check your email" message', (tester) async {
    final rec = Recorder();
    final state = await _pump(tester, rec, const ForgotPasswordScreen());

    await tester.enterText(find.byType(TextFormField), 'nobody@example.org');
    await tester.tap(find.text('Send link'));
    await tester.pumpAndSettle();

    expect(rec.calls, contains('POST /auth/reset/request'));
    expect(find.text('Check your email for a link.'), findsOneWidget);
    await _teardown(tester, state);
  });

  testWidgets('forgot password: rate limit is a plain sentence, not a status code', (tester) async {
    final rec = Recorder()..resetStatus = 429;
    final state = await _pump(tester, rec, const ForgotPasswordScreen());

    await tester.enterText(find.byType(TextFormField), 'amma@example.org');
    await tester.tap(find.text('Send link'));
    await tester.pumpAndSettle();

    expect(find.textContaining('wait a minute'), findsOneWidget);
    expect(find.textContaining('429'), findsNothing);
    await _teardown(tester, state);
  });

  testWidgets('verify email: one screen, a 60 s cooldown, six digits confirm', (tester) async {
    final rec = Recorder();
    final state = await _pump(tester, rec, const VerifyEmailScreen(), lang: Lang.te);

    expect(find.text('amma@example.org కు 6 అంకెల కోడ్ పంపాం'), findsOneWidget);
    expect(find.text('60 సె. తర్వాత మళ్ళీ పంపండి'), findsOneWidget);
    expect(rec.calls, contains('POST /auth/verify/request'));

    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();

    expect(rec.calls, contains('POST /auth/verify/confirm'));
    expect(state.needsVerification, isFalse);
    expect(find.byType(VerifyEmailScreen), findsNothing, reason: 'closed after success');
    await _teardown(tester, state);
  });

  testWidgets('verify email: right after sign-up it does not send a second code', (tester) async {
    final rec = Recorder();
    SharedPreferences.setMockInitialValues({});
    // _pump builds a fresh state; mark the sign-up code as sent before the
    // screen's first frame by opening it from a state that already has it.
    final state = await _pump(tester, rec, const SizedBox());
    state.verifyCodeSent = true;
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => AppScope(
        state: state,
        child: StringsProvider(lang: Lang.en, child: child!),
      ),
      home: const VerifyEmailScreen(),
    ));
    await tester.pump();
    await tester.pump();

    expect(rec.calls.where((c) => c == 'POST /auth/verify/request'), isEmpty,
        reason: 'a new code would void the one already in the mailbox');
    expect(find.text('Send again in 60 s'), findsOneWidget);
    await _teardown(tester, state);
  });

  testWidgets('verify email: a wrong code says so in plain words', (tester) async {
    final rec = Recorder()..confirmStatus = 400;
    final state = await _pump(tester, rec, const VerifyEmailScreen());

    await tester.enterText(find.byType(TextField), '000000');
    await tester.pumpAndSettle();

    expect(find.text('That code is wrong or too old. Ask for a new one.'), findsOneWidget);
    expect(state.needsVerification, isTrue);
    await _teardown(tester, state);
  });

  testWidgets('account: this phone marked, another phone signed out after confirming', (tester) async {
    // Tall enough that the lazy list builds every row.
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final rec = Recorder();
    final state = await _pump(tester, rec, const AccountScreen());

    expect(find.text('Xiaomi Redmi Note 12'), findsOneWidget);
    expect(find.text('This phone'), findsOneWidget);
    expect(find.text('Samsung SM-A515F'), findsOneWidget);
    // Only the other phone has a Sign out button.
    final signOut = find.widgetWithText(FilledButton, 'Sign out');
    expect(signOut, findsOneWidget);
    expect(tester.getSize(signOut).height, greaterThanOrEqualTo(48));

    await tester.tap(signOut);
    await tester.pumpAndSettle();
    expect(find.text('Sign out Samsung SM-A515F?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign out').last);
    await tester.pumpAndSettle();

    expect(rec.calls, contains('DELETE /auth/sessions/${'b' * 32}'));
    expect(find.text('Samsung SM-A515F'), findsNothing);
    expect(find.text('Sign out on all phones'), findsOneWidget);
    expect(find.text('Change password'), findsOneWidget);
    expect(find.text('Delete account'), findsOneWidget);
    await _teardown(tester, state);
  });

  test('every new account string exists in both languages', () {
    const keys = [
      'errNetwork', 'errSessionEnded', 'errBadLogin', 'errForbidden', 'errNotFound',
      'errRateLimit', 'errServer', 'errGeneric', 'errTryAgain', 'errCheckFields',
      'errBreached', 'errPasswordLong', 'errInvalidCode', 'errWrongPassword',
      'errSameEmail', 'errEmailTaken', 'errSignupClosed', 'errPending', 'errVerifyEmail',
      'forgotPassword', 'forgotTitle', 'forgotLede', 'forgotSend', 'forgotSent',
      'forgotSentBody', 'backToSignIn', 'verifyTitle', 'verifySent', 'verifyCode',
      'verifyConfirm', 'verifyResend', 'verifyResendIn', 'verifyResent', 'verifyDone',
      'verifyLater', 'verifyBanner', 'accountTitle', 'phonesSignedIn', 'thisPhone',
      'lastUsed', 'signOutPhone', 'signOutPhoneTitle', 'signOutPhoneBody',
      'signOutPhoneDone', 'signOutAll', 'signOutAllBody', 'changePassword',
      'currentPassword', 'newPassword', 'showPassword', 'hidePassword', 'savePassword',
      'passwordChanged', 'loadFailed', 'unknownDevice',
    ];
    for (final k in keys) {
      final en = const S(Lang.en)(k);
      final te = const S(Lang.te)(k);
      expect(en, isNot(k), reason: 'missing English for $k');
      expect(te, isNot(en), reason: 'missing Telugu for $k');
    }
  });
}
