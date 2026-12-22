// A wrong password on the sign-in form. The live project answers a wrong
// password and an unknown address with the same code (invalid-credential); the
// app showed only 「認証に失敗しました。」 for it.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/app.dart' show appScaffoldMessengerKey;
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/auth/screens/auth_screen.dart';
import 'package:strategy_game/services/auth/auth_service.dart';

/// Refuses every sign-in with [code].
class _Auth implements AuthService {
  _Auth(this.code);
  final String code;
  final tries = <String>[];

  @override
  Future<UserCredential> signInWithEmail(String email, String password) async {
    tries.add(email);
    throw FirebaseAuthException(code: code);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError('${invocation.memberName}');
}

const _texts = {
  'ja': {
    'invalid-credential': 'メールアドレスまたはパスワードが違います。',
    'user-not-found': 'このメールアドレスのアカウントが見つかりません。',
    'wrong-password': 'パスワードが違います。',
    'internal-error': '認証に失敗しました。',
  },
  'en': {
    'invalid-credential': 'The email address or password is wrong.',
    'user-not-found': 'No account found with this email.',
    'wrong-password': 'Incorrect password.',
    'internal-error': 'Authentication failed.',
  },
};

void main() {
  for (final lang in _texts.keys) {
    for (final code in _texts[lang]!.keys) {
      testWidgets('$code ($lang)', (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final auth = _Auth(code);
        await tester.pumpWidget(ProviderScope(
          overrides: [authServiceProvider.overrideWithValue(auth)],
          child: MaterialApp(
            scaffoldMessengerKey: appScaffoldMessengerKey,
            theme: AppTheme.darkTheme,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const AuthScreen(),
          ),
        ));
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
  }
}
