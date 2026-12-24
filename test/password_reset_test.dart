// 「パスワードを忘れた方」 on the sign-in form: the dialog asks for the address,
// Firebase mails the link in the app's language, and the text after sending
// doesn't give away whether the address has an account. A problem shows in the
// dialog, which stays open to try again.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/auth/screens/auth_screen.dart';
import 'package:strategy_game/features/auth/widgets/password_reset_dialog.dart';
import 'package:strategy_game/services/auth/auth_service.dart';
import 'package:strategy_game/services/auth/firebase_auth_service.dart';

/// Records the reset emails asked for; nothing else may be called here.
class _Auth implements AuthService {
  final sent = <(String, String)>[];
  Object? problem;
  Completer<void>? hold;

  @override
  Future<void> sendPasswordResetEmail(String email, {required String languageCode}) async {
    sent.add((email, languageCode));
    await hold?.future;
    final p = problem;
    if (p != null) throw p;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

/// Records what the service asks Firebase for, in order.
class _FirebaseAuth implements FirebaseAuth {
  final calls = <String>[];

  @override
  Future<void> setLanguageCode(String? languageCode) async => calls.add('language $languageCode');

  @override
  Future<void> sendPasswordResetEmail({
    required String email,
    ActionCodeSettings? actionCodeSettings,
  }) async =>
      calls.add('email $email');

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

const _t = {
  'ja': {
    'signIn': 'ログイン',
    'register': '登録',
    'forgot': 'パスワードを忘れた方',
    'title': 'パスワードの再設定',
    'intro': '再設定用のメールをお送りします。\n登録したアドレスを入力してください。',
    'send': 'メールを送信',
    'cancel': 'キャンセル',
    'close': '閉じる',
    'sent': 'player@example.com\nこのアドレスが登録されていれば、数分以内に再設定用のメールが届きます。\n\n'
        '届かないときは、迷惑メールフォルダとアドレスをご確認ください。',
    'empty': 'メールアドレスは必須です。',
    'wrong': '有効なメールアドレスを入力してください。',
    'invalid-email': '無効なメールアドレスです。',
    'too-many-requests': '送信回数が多すぎます。時間をおいて、もう一度お試しください。',
    'network-request-failed': '送信できませんでした。通信状況を確認して、もう一度お試しください。',
  },
  'en': {
    'signIn': 'Sign In',
    'register': 'Register',
    'forgot': 'Forgot password?',
    'title': 'Reset password',
    'intro': "Enter your account's email address. We'll send you an email to set a new password.",
    'send': 'Send email',
    'cancel': 'Cancel',
    'close': 'Close',
    'sent': "If player@example.com is registered, you'll get an email with a link within a few minutes.\n\n"
        "If it doesn't arrive, check your spam folder and the address above.",
    'empty': 'Email is required.',
    'wrong': 'Enter a valid email address.',
    'invalid-email': 'Invalid email address.',
    'too-many-requests': 'Too many attempts. Please wait a while and try again.',
    'network-request-failed': "The email couldn't be sent. Check your connection and try again.",
  },
};

void main() {
  late _Auth auth;
  setUp(() => auth = _Auth());

  Future<void> show(WidgetTester tester, String lang, Widget home, {required Size size}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [authServiceProvider.overrideWithValue(auth)],
      child: MaterialApp(
        theme: AppTheme.darkTheme,
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// The sign-in form, as the player reaches it.
  Future<void> openSignIn(WidgetTester tester, String lang) async {
    await show(tester, lang, const AuthScreen(), size: const Size(390, 844));
    await tester.tap(find.widgetWithText(OutlinedButton, _t[lang]!['signIn']!));
    await tester.pumpAndSettle();
  }

  Future<void> tapForgot(WidgetTester tester, String lang) async {
    final forgot = find.widgetWithText(TextButton, _t[lang]!['forgot']!);
    await tester.ensureVisible(forgot);
    await tester.pumpAndSettle();
    await tester.tap(forgot);
    await tester.pumpAndSettle();
  }

  // The form's first field is the address, its second the password.
  Finder formEmail() => find.byType(TextFormField).first;
  Finder dialogEmail() =>
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextFormField));
  String textIn(WidgetTester tester, Finder field) =>
      tester.widget<TextFormField>(field).controller!.text;
  Finder dialogButton(String label) =>
      find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(TextButton, label));

  for (final lang in _t.keys) {
    final t = _t[lang]!;

    group(lang, () {
      testWidgets('only the sign-in form has the button', (tester) async {
        await openSignIn(tester, lang);
        expect(find.text(t['forgot']!), findsOneWidget);

        await tester.tap(find.text(t['register']!)); // the tab
        await tester.pumpAndSettle();
        expect(find.text(t['forgot']!), findsNothing);
        expect(auth.sent, isEmpty);
      });

      testWidgets('sends the email in the language of the app', (tester) async {
        await openSignIn(tester, lang);
        await tester.enterText(formEmail(), ' player@example.com ');
        await tapForgot(tester, lang);

        expect(find.text(t['title']!), findsOneWidget);
        expect(find.text(t['intro']!), findsOneWidget);
        expect(textIn(tester, dialogEmail()), 'player@example.com');
        expect(auth.sent, isEmpty, reason: 'nothing goes out before the send button');

        await tester.tap(dialogButton(t['send']!));
        await tester.pumpAndSettle();
        expect(auth.sent, [('player@example.com', lang)]);
        expect(find.text(t['sent']!), findsOneWidget);
        expect(dialogEmail(), findsNothing);
        expect(dialogButton(t['send']!), findsNothing);
        expect(dialogButton(t['cancel']!), findsNothing);

        await tester.tap(dialogButton(t['close']!));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(textIn(tester, formEmail()), 'player@example.com');
      });

      testWidgets('an empty or wrong address is not sent', (tester) async {
        await openSignIn(tester, lang);
        await tapForgot(tester, lang);

        await tester.tap(dialogButton(t['send']!));
        await tester.pumpAndSettle();
        expect(find.text(t['empty']!), findsOneWidget);

        await tester.enterText(dialogEmail(), 'player@');
        await tester.tap(dialogButton(t['send']!));
        await tester.pumpAndSettle();
        expect(find.text(t['wrong']!), findsOneWidget);
        expect(auth.sent, isEmpty);

        // The keyboard's own send key works too.
        await tester.enterText(dialogEmail(), 'player@example.com');
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
        expect(auth.sent, [('player@example.com', lang)]);

        // Back on the form, the address is there to sign in with.
        await tester.tap(dialogButton(t['close']!));
        await tester.pumpAndSettle();
        expect(textIn(tester, formEmail()), 'player@example.com');
      });

      for (final code in ['invalid-email', 'too-many-requests', 'network-request-failed']) {
        testWidgets('$code shows in the dialog, and it can be sent again', (tester) async {
          auth.problem = FirebaseAuthException(code: code);
          await openSignIn(tester, lang);
          await tester.enterText(formEmail(), 'player@example.com');
          await tapForgot(tester, lang);
          await tester.tap(dialogButton(t['send']!));
          await tester.pumpAndSettle();
          expect(find.text(t[code]!), findsOneWidget);
          expect(find.text(t['sent']!), findsNothing);

          auth.problem = null;
          await tester.tap(dialogButton(t['send']!));
          await tester.pumpAndSettle();
          expect(find.text(t[code]!), findsNothing);
          expect(find.text(t['sent']!), findsOneWidget);
          expect(auth.sent, hasLength(2));
        });
      }

      // The narrowest iPhone the app runs on, with its keyboard and large text.
      testWidgets('the dialog fits a small phone with large text', (tester) async {
        tester.view.viewInsets = const FakeViewPadding(bottom: 253);
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await show(tester, lang, const PasswordResetDialog(), size: const Size(320, 568));

        Future<void> scrollTo(String label) async {
          await tester.ensureVisible(dialogButton(label));
          await tester.pump();
          expect(dialogButton(label).hitTestable(), findsOneWidget);
        }

        Future<void> send() async {
          await scrollTo(t['cancel']!);
          await scrollTo(t['send']!);
          await tester.tap(dialogButton(t['send']!));
          await tester.pumpAndSettle();
        }

        await send();
        expect(find.text(t['empty']!), findsOneWidget);

        auth.problem = FirebaseAuthException(code: 'network-request-failed');
        await tester.enterText(dialogEmail(), 'player@example.com');
        await send();
        expect(find.text(t['network-request-failed']!), findsOneWidget);

        auth.problem = null;
        await send();
        expect(find.text(t['sent']!), findsOneWidget);
        expect(dialogButton(t['close']!).hitTestable(), findsOneWidget);
      });
    });
  }

  testWidgets('an address without an account gets the same text', (tester) async {
    auth.problem = FirebaseAuthException(code: 'user-not-found');
    await openSignIn(tester, 'ja');
    await tester.enterText(formEmail(), 'player@example.com');
    await tapForgot(tester, 'ja');
    await tester.tap(dialogButton('メールを送信'));
    await tester.pumpAndSettle();
    expect(find.text(_t['ja']!['sent']!), findsOneWidget);
  });

  testWidgets('one tap, one email', (tester) async {
    auth.hold = Completer<void>();
    await openSignIn(tester, 'ja');
    await tester.enterText(formEmail(), 'player@example.com');
    await tapForgot(tester, 'ja');
    final send = tester.getCenter(dialogButton('メールを送信'));
    await tester.tapAt(send);
    await tester.pump();

    // On its way: a second tap, the keyboard's send key and Cancel do nothing.
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.byType(CircularProgressIndicator)),
        findsOneWidget);
    await tester.tapAt(send);
    await tester.pump();
    expect(tester.widget<TextButton>(dialogButton('キャンセル')).onPressed, isNull);
    expect(auth.sent, hasLength(1));

    auth.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text(_t['ja']!['sent']!), findsOneWidget);
    expect(auth.sent, hasLength(1));
  });

  testWidgets('closing the dialog while the email is on its way breaks nothing', (tester) async {
    auth.hold = Completer<void>();
    await openSignIn(tester, 'ja');
    await tester.enterText(formEmail(), 'player@example.com');
    await tapForgot(tester, 'ja');
    await tester.tap(dialogButton('メールを送信'));
    await tester.pump();
    await tester.tapAt(const Offset(10, 10)); // outside the dialog
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);

    auth.hold!.complete();
    await tester.pumpAndSettle();
    expect(find.text('パスワードを忘れた方'), findsOneWidget);
    expect(textIn(tester, formEmail()), 'player@example.com');
  });

  test('the language is set before the email is asked for', () async {
    final firebase = _FirebaseAuth();
    await FirebaseAuthService(auth: firebase).sendPasswordResetEmail('player@example.com', languageCode: 'ja');
    expect(firebase.calls, ['language ja', 'email player@example.com']);
  });
}
