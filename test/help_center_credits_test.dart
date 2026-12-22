// The home music (assets/audio/bgm_home.mp3) is "Dark Ambience Loop" under
// CC BY 3.0: the Help Center shows the artist's credit line and the licence with
// its address, in both languages. Other music needs its own credit, or none.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/settings/screens/help_center_screen.dart';

const _shared = [
  'Dark Ambience Loop by Iwan Gabovitch',
  'http://opengameart.org/users/qubodup',
  'https://creativecommons.org/licenses/by/3.0/',
];

const _byLanguage = {
  'ja': ['5. クレジット', 'ホーム画面のBGM', 'ライセンス：CC BY 3.0\nクリエイティブ・コモンズ 表示 3.0 非移植'],
  'en': ['5. Credits', 'Home screen music', 'License: CC BY 3.0\nCreative Commons Attribution 3.0 Unported'],
};

void main() {
  test('the credited music is the file in the app', () {
    expect(File('assets/audio/bgm_home.mp3').lengthSync(), 615213);
  });

  for (final lang in _byLanguage.keys) {
    testWidgets('the Help Center credits the home music ($lang)', (tester) async {
      // The narrowest iPhone the app runs on.
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final opened = <String>[];
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, (call) async {
        if (call.method == 'launch') opened.add((call.arguments as Map)['url'] as String);
        return true;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(launcher, null));

      await tester.pumpWidget(MaterialApp(
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const HelpCenterScreen(),
      ));

      for (final line in [..._byLanguage[lang]!, ..._shared]) {
        expect(find.text(line), findsOneWidget, reason: line);
      }

      for (final address in _shared.skip(1)) {
        await tester.ensureVisible(find.text(address));
        await tester.pumpAndSettle();
        await tester.tap(find.text(address));
        await tester.pumpAndSettle();
      }
      expect(opened, [
        'https://opengameart.org/users/qubodup',
        'https://creativecommons.org/licenses/by/3.0/',
      ]);
    });
  }
}
