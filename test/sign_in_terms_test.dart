// The sign-in screen says that going on means agreeing to the terms and the
// privacy policy: a new player has to be able to read that line and to open
// both pages there. The line and the guest link were too faint (2.2 to 1), and
// neither page could be opened before signing in.
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/app.dart' show appScaffoldMessengerKey;
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/auth/screens/auth_screen.dart';
import 'package:strategy_game/services/auth/auth_service.dart';

const _site = 'https://steelverdict-81c34.web.app';

const _texts = {
  'ja': (
    guest: 'ゲストとして続ける',
    line: '続けることで\n利用規約とプライバシーポリシーに同意します',
    terms: '利用規約',
    privacy: 'プライバシーポリシー',
    signIn: 'ログイン',
  ),
  'en': (
    guest: 'Continue as Guest',
    line: 'By continuing, you agree to our\nTerms & Privacy Policy',
    terms: 'Terms of Use',
    privacy: 'Privacy Policy',
    signIn: 'Sign In',
  ),
};

class _NoAuth implements AuthService {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// Shows the screen and returns the addresses it opens. [works] is the phone's
/// answer when it is asked to open one.
Future<List<String>> _show(
  WidgetTester tester,
  String lang, {
  Size size = const Size(390, 844),
  double textScale = 1,
  bool works = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  final opened = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
    call,
  ) async {
    if (call.method == 'launch') {
      opened.add((call.arguments as Map)['url'] as String);
    }
    return works;
  });
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      null,
    ),
  );

  await tester.pumpWidget(
    ProviderScope(
      overrides: [authServiceProvider.overrideWithValue(_NoAuth())],
      child: MaterialApp(
        scaffoldMessengerKey: appScaffoldMessengerKey,
        theme: AppTheme.darkTheme,
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AuthScreen(),
      ),
    ),
  );
  return opened;
}

Future<void> _openBoth(WidgetTester tester, String lang) async {
  for (final label in [_texts[lang]!.terms, _texts[lang]!.privacy]) {
    final link = find.widgetWithText(TextButton, label);
    await tester.ensureVisible(link);
    await tester.pump();
    expect(tester.getSize(link).height, greaterThanOrEqualTo(44));
    await tester.tap(link);
    await tester.pumpAndSettle();
  }
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  const pages = ['$_site/terms.html', '$_site/privacy.html'];

  for (final lang in _texts.keys) {
    final t = _texts[lang]!;

    testWidgets('the guest link and the terms line are readable ($lang)', (
      tester,
    ) async {
      await _show(tester, lang);
      final background = tester
          .widgetList<Container>(find.byType(Container))
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .map((decoration) => decoration.gradient)
          .whereType<LinearGradient>()
          .first;
      for (final text in [t.guest, t.line]) {
        final color = tester.widget<Text>(find.text(text)).style!.color!;
        for (final behind in background.colors) {
          expect(_contrast(color, behind), greaterThanOrEqualTo(4.5));
        }
      }
    });

    testWidgets('both pages open from the first view ($lang)', (tester) async {
      final opened = await _show(tester, lang);
      await _openBoth(tester, lang);
      expect(opened, pages);
    });

    testWidgets('both pages open from the email form ($lang)', (tester) async {
      final opened = await _show(tester, lang);
      await tester.tap(find.widgetWithText(OutlinedButton, t.signIn));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsNWidgets(2));
      await _openBoth(tester, lang);
      expect(opened, pages);
    });

    testWidgets('they fit on a small phone with large text ($lang)', (
      tester,
    ) async {
      final opened = await _show(
        tester,
        lang,
        size: const Size(320, 568),
        textScale: 2,
      );
      await _openBoth(tester, lang);
      expect(opened, pages);
    });
  }

  testWidgets('says so when a page cannot be opened', (tester) async {
    await _show(tester, 'ja', works: false);
    final l10n = AppLocalizations.of(tester.element(find.byType(AuthScreen)))!;
    final link = find.widgetWithText(TextButton, _texts['ja']!.terms);
    await tester.ensureVisible(link);
    await tester.pump();
    await tester.tap(link);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l10n.linkOpenFailed), findsOneWidget);
  });
}
