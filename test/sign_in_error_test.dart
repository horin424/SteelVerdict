// What the player reads when signing in fails: on the form, on the guest start
// and when linking an address. For a wrong password (the live project answers
// it and an unknown address with the same code, invalid-credential), for no
// connection and for too many tries it used to be only 「認証に失敗しました。」.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/app.dart' show appScaffoldMessengerKey;
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/auth/screens/account_link_screen.dart';
import 'package:strategy_game/features/auth/screens/auth_screen.dart';
import 'package:strategy_game/services/auth/auth_service.dart';

/// Refuses every sign-in with [code].
class _Auth implements AuthService {
  _Auth(this.code);
  final String code;
  final tries = <String>[];

  Never _refuse(String who) {
    tries.add(who);
    throw FirebaseAuthException(code: code);
  }

  @override
  Future<UserCredential> signInWithEmail(String email, String password) async => _refuse(email);

  @override
  Future<UserCredential> signInAnonymously() async => _refuse('guest');

  @override
  Future<UserCredential> linkWithEmail(String email, String password) async => _refuse('link $email');

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

const _texts = {
  'ja': {
    'invalid-credential': 'メールアドレスまたはパスワードが違います。',
    'user-not-found': 'このメールアドレスのアカウントが見つかりません。',
    'wrong-password': 'パスワードが違います。',
    'network-request-failed': '接続できませんでした。通信状況を確認して、もう一度お試しください。',
    'too-many-requests': '試行回数が多すぎます。時間をおいて、もう一度お試しください。',
    'quota-exceeded': '試行回数が多すぎます。時間をおいて、もう一度お試しください。',
    'internal-error': '認証に失敗しました。',
  },
  'en': {
    'invalid-credential': 'The email address or password is wrong.',
    'user-not-found': 'No account found with this email.',
    'wrong-password': 'Incorrect password.',
    'network-request-failed': "Couldn't connect. Check your internet connection and try again.",
    'too-many-requests': 'Too many attempts. Please wait a while and try again.',
    'quota-exceeded': 'Too many attempts. Please wait a while and try again.',
    'internal-error': 'Authentication failed.',
  },
};

/// Everything else that can stop the guest start.
const _guestOther = {'ja': 'サインインに失敗しました。', 'en': 'Failed to sign in.'};

Future<void> _show(WidgetTester tester, _Auth auth, String lang, Widget screen) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [authServiceProvider.overrideWithValue(auth)],
    child: MaterialApp(
      scaffoldMessengerKey: appScaffoldMessengerKey,
      theme: AppTheme.darkTheme,
      locale: Locale(lang),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: screen,
    ),
  ));
}

void main() {
  for (final lang in _texts.keys) {
    for (final code in _texts[lang]!.keys) {
      testWidgets('$code ($lang)', (tester) async {
        final auth = _Auth(code);
        await _show(tester, auth, lang, const AuthScreen());
        final signIn = lang == 'ja' ? 'ログイン' : 'Sign In';
        await tester.tap(find.widgetWithText(OutlinedButton, signIn));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField).first, 'player@example.com');
        await tester.enterText(find.byType(TextFormField).last, 'not-the-password');
        await tester.tap(find.widgetWithText(ElevatedButton, signIn));
        await tester.pumpAndSettle();

        expect(auth.tries, ['player@example.com']);
        for (final text in _texts[lang]!.values) {
          expect(find.text(text), text == _texts[lang]![code] ? findsOneWidget : findsNothing, reason: text);
        }

        // The way out stays within reach under the message.
        final forgot = find.text(lang == 'ja' ? 'パスワードを忘れた方' : 'Forgot password?');
        expect(forgot.hitTestable(), findsOneWidget);
      });
    }

    for (final code in ['network-request-failed', 'too-many-requests', 'internal-error']) {
      testWidgets('guest start: $code ($lang)', (tester) async {
        final auth = _Auth(code);
        await _show(tester, auth, lang, const AuthScreen());
        await tester.tap(find.text(lang == 'ja' ? 'ゲストとして続ける' : 'Continue as Guest'));
        await tester.pumpAndSettle();

        expect(auth.tries, ['guest']);
        expect(find.text(code == 'internal-error' ? _guestOther[lang]! : _texts[lang]![code]!), findsOneWidget);
      });
    }

    for (final code in ['network-request-failed', 'too-many-requests', 'internal-error']) {
      testWidgets('linking an address: $code ($lang)', (tester) async {
        final auth = _Auth(code);
        await _show(tester, auth, lang, const AccountLinkScreen());
        await tester.enterText(find.byType(TextFormField).first, 'player@example.com');
        await tester.enterText(find.byType(TextFormField).last, 'a-password');
        await tester.tap(find.byType(ElevatedButton));
        await tester.pumpAndSettle();

        expect(auth.tries, ['link player@example.com']);
        expect(find.text(_texts[lang]![code]!), findsOneWidget);
      });
    }
  }
}
