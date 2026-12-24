import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/features/splash/splash_screen.dart';

const _res = 'android/app/src/main/res';

/// What the phone shows until the app draws its own start screen. In white it
/// was a flash before a dark app.
void main() {
  testWidgets('it has the colour of the start screen', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initializationProvider.overrideWith((_) => Completer<void>().future),
        ],
        child: const MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: SplashScreen(),
        ),
      ),
    );
    final ground = tester
        .widgetList<Container>(find.byType(Container))
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .map((box) => box.gradient)
        .whereType<LinearGradient>()
        .first;
    expect(_iPhone(), ground.colors[1], reason: 'iPhone');
    expect(_android(), ground.colors[1], reason: 'Android');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30)); // Its waiting times.
  });

  test('iPhone: the clock on it is white', () {
    final info = File('ios/Runner/Info.plist').readAsStringSync();
    final white = RegExp(
      r'<key>UIStatusBarStyle</key>\s*'
      r'<string>UIStatusBarStyleLightContent</string>',
    );
    expect(white.hasMatch(info), isTrue);
  });

  // Android 12 and newer take the colour for their own start picture, because
  // it is one plain colour. NormalTheme is the window behind the running app.
  for (final folder in ['values', 'values-night']) {
    for (final theme in ['LaunchTheme', 'NormalTheme']) {
      test('Android: $theme in $folder uses it', () {
        final styles = File('$_res/$folder/styles.xml').readAsStringSync();
        final style = RegExp(
          '<style name="$theme".*?</style>',
          dotAll: true,
        ).firstMatch(styles)![0]!;
        final background = RegExp(
          r'<item name="android:windowBackground">(.*?)</item>',
        ).allMatches(style).single[1];
        expect(background, '@color/first_screen');
      });
    }
  }

  test('Android: no other folder says something else', () {
    final themes = [
      for (final file in Directory(_res).listSync(recursive: true))
        if (file is File && file.path.endsWith('.xml'))
          if (RegExp(
            'LaunchTheme|NormalTheme|windowSplashScreen|name="first_screen"',
          ).hasMatch(file.readAsStringSync()))
            file.path.replaceAll(r'\', '/').substring(_res.length + 1),
    ]..sort();
    expect(themes, [
      'values-night/styles.xml',
      'values/colors.xml',
      'values/styles.xml',
    ]);
  });
}

Color _iPhone() {
  final storyboard = File(
    'ios/Runner/Base.lproj/LaunchScreen.storyboard',
  ).readAsStringSync();
  final colour = RegExp(
    r'<color key="backgroundColor" red="([\d.]+)" green="([\d.]+)" '
    r'blue="([\d.]+)" alpha="1"',
  ).allMatches(storyboard).single;
  int part(int group) => (double.parse(colour.group(group)!) * 255).round();
  return Color.fromARGB(255, part(1), part(2), part(3));
}

Color _android() {
  final colors = File('$_res/values/colors.xml').readAsStringSync();
  final hex = RegExp(
    r'<color name="first_screen">#([0-9A-Fa-f]{6})</color>',
  ).allMatches(colors).single[1]!;
  return Color(0xFF000000 | int.parse(hex, radix: 16));
}
