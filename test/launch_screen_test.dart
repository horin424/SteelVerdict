import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/features/splash/splash_screen.dart';

/// The iPhone shows LaunchScreen.storyboard until the app draws its own start
/// screen. In white it was a flash before a dark app.
void main() {
  testWidgets('it has the colour of the start screen', (tester) async {
    final storyboard = File(
      'ios/Runner/Base.lproj/LaunchScreen.storyboard',
    ).readAsStringSync();
    final colour = RegExp(
      r'<color key="backgroundColor" red="([\d.]+)" green="([\d.]+)" '
      r'blue="([\d.]+)" alpha="1"',
    ).allMatches(storyboard).single;
    int part(int group) => (double.parse(colour.group(group)!) * 255).round();
    final launch = Color.fromARGB(255, part(1), part(2), part(3));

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
    expect(launch, ground.colors[1]);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30)); // Its waiting times.
  });

  test('the clock on it is white', () {
    final info = File('ios/Runner/Info.plist').readAsStringSync();
    final white = RegExp(
      r'<key>UIStatusBarStyle</key>\s*'
      r'<string>UIStatusBarStyleLightContent</string>',
    );
    expect(white.hasMatch(info), isTrue);
  });
}
