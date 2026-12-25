// The app's windows on small phones, on phones held sideways, with larger text
// and with the keyboard open. Nothing may be cut off for good: on an iPhone SE
// the unlock window lost its Cancel button, on the smallest phones the
// purchase, and with the keyboard open the delete window fell apart.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/reports/ai_report_sheet.dart';
import 'package:strategy_game/features/settings/widgets/language_selector.dart';
import 'package:strategy_game/models/scenario_model.dart';
import 'whole_app.dart';

Future<void> scrollTo(WidgetTester tester, Finder widget) async {
  await tester.ensureVisible(widget);
  await tester.pump();
}

Future<void> scrollToAndTap(WidgetTester tester, Finder widget) async {
  await scrollTo(tester, widget);
  await tester.tap(widget);
  await settle(tester);
}

/// Each of [texts] can be scrolled into sight.
Future<void> expectWithinReach(
  WidgetTester tester,
  List<Finder> texts,
  String where,
) async {
  for (final text in texts) {
    await scrollTo(tester, text);
    expectInSight(tester, text, where);
  }
}

/// What to type can be read in full, and with the keyboard open, what is typed
/// and the two buttons are in sight. A phone held sideways has hardly any room
/// left: there the buttons may need scrolling.
Future<void> expectUsableWithKeyboard(
  WidgetTester tester,
  List<String> buttons,
  String where,
) async {
  expectNothingCut(tester, where);
  final field = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(EditableText),
  );
  await scrollToAndTap(tester, field);
  await openKeyboard(tester);
  expectInSight(tester, field, '$where, keyboard open');
  for (final text in buttons) {
    final button = find.widgetWithText(TextButton, text);
    if (where.contains('sideways')) await scrollTo(tester, button);
    expectInSight(tester, button, '$where, keyboard open');
  }
  FocusManager.instance.primaryFocus?.unfocus();
}

/// The tests, in [lang]. Each language has a test file of its own, so that both
/// run at the same time.
void testSmallWindows(String lang) {
  final locked = ScenarioModel.defaults().firstWhere(
    (s) => s.scenarioId == 'scenario_002',
  );

  setUpAll(loadAppFonts);

  final l10n = lookupAppLocalizations(Locale(lang));

  testWidgets('unlock a scenario ($lang)', (tester) async {
    await openApp(tester, [
      RouteNames.home,
      '${RouteNames.scenarios}/standard',
    ], lang: lang);
    await scrollToAndTap(tester, find.text(locked.localizedTitle(lang)));
    final texts = [
      for (final text in [
        l10n.unlockScenarioTitle,
        l10n.unlockWatchAd,
        l10n.unlockPurchase,
        l10n.cancel,
      ])
        find.text(text),
    ];
    await onEveryPhone(tester, (where) async {
      if (!where.contains('sideways') && where.endsWith('1.0')) {
        // Without scrolling.
        for (final text in texts) {
          expectInSight(tester, text, where);
        }
      }
      await expectWithinReach(tester, texts, where);
    });
    await closeApp(tester);
  });

  testWidgets('choose with a pack already bought ($lang)', (tester) async {
    await openApp(
      tester,
      [RouteNames.home, '${RouteNames.scenarios}/standard'],
      lang: lang,
      account: const {'scenarioPack1Unlocked': true},
    );
    await scrollToAndTap(tester, find.text(locked.localizedTitle(lang)));
    await onEveryPhone(
      tester,
      (where) =>
          expectWithinReach(tester, [find.text(l10n.unlockWithPack)], where),
    );
    await scrollToAndTap(tester, find.text(l10n.unlockWithPack));
    await onEveryPhone(tester, (where) async {
      await expectWithinReach(tester, [
        find.text(locked.localizedTitle(lang), skipOffstage: false).last,
      ], where);
      expectInSight(tester, find.text(l10n.packPickConfirm(2)), where);
      expectInSight(tester, find.text(l10n.cancel).last, where);
    });
    await closeApp(tester);
  });

  testWidgets('choose the language ($lang)', (tester) async {
    await openApp(tester, [RouteNames.settings], lang: lang);
    await scrollToAndTap(tester, find.text(l10n.settingsLanguage));
    await onEveryPhone(tester, (where) async {
      await expectWithinReach(tester, [
        for (final name in ['English', '日本語'])
          find.descendant(
            of: find.byType(LanguageSelector),
            matching: find.text(name),
          ),
      ], where);
    });
    await closeApp(tester);
  });

  testWidgets(
    'a swipe down closes them ($lang)',
    (tester) async {
      Future<void> swipeAway(String heading) async {
        expect(find.text(heading), findsOneWidget);
        await tester.fling(find.text(heading), const Offset(0, 300), 1000);
        await settle(tester);
        expect(find.text(heading), findsNothing);
      }

      await openApp(tester, [RouteNames.settings], lang: lang);
      await scrollToAndTap(tester, find.text(l10n.settingsLanguage));
      await swipeAway(l10n.settingsSelectLanguage);
      await closeApp(tester);

      await openApp(tester, [
        RouteNames.home,
        '${RouteNames.scenarios}/standard',
      ], lang: lang);
      await scrollToAndTap(tester, find.text(locked.localizedTitle(lang)));
      await swipeAway(l10n.unlockScenarioTitle);
      await closeApp(tester);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('my race ($lang)', (tester) async {
    await openApp(tester, [RouteNames.gameHub], lang: lang);
    await scrollToAndTap(tester, find.text(l10n.gameHubMyRace));
    await onEveryPhone(tester, (where) async {
      await expectWithinReach(tester, [
        find.text(l10n.myRaceStats),
        find.textContaining(l10n.statLife, findRichText: true).last,
      ], where);
    });
    await closeApp(tester);
  });

  testWidgets('saved strategies ($lang)', (tester) async {
    await openApp(
      tester,
      [RouteNames.home, '${RouteNames.battle}/scenario_001/normal'],
      lang: lang,
      strategies: {for (var i = 1; i < 10; i++) 'Plan $i': 'Hold the ridge.'},
    );
    await scrollToAndTap(tester, find.text(l10n.battleLoadSaved));
    await onEveryPhone(tester, (where) async {
      for (final text in [
        l10n.savedStrategiesTitle,
        l10n.savedStrategiesCount(9),
      ]) {
        expectInSight(tester, find.text(text), where);
      }
      expectInSight(tester, find.byTooltip(l10n.delete).first, where);
    });
    await closeApp(tester);
  });

  testWidgets('delete a saved strategy ($lang)', (tester) async {
    // As long as a name may be.
    final name = lang == 'ja'
        ? '黄昏の山脈を守る作戦' * 4
        : 'Hold the ridge at' * 2 + ' dawn';
    await openApp(
      tester,
      [RouteNames.home, '${RouteNames.battle}/scenario_001/normal'],
      lang: lang,
      strategies: {name: 'Hold the ridge.'},
    );
    await scrollToAndTap(tester, find.text(l10n.battleLoadSaved));
    await tester.tap(find.byTooltip(l10n.delete));
    await settle(tester);
    Finder inWindow(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );
    await onEveryPhone(tester, (where) async {
      for (final text in [
        l10n.savedStrategyDeleteConfirm,
        name,
        l10n.cancel,
        l10n.delete,
      ]) {
        expectInSight(tester, inWindow(text), where);
      }
      expectNothingCut(tester, where);
    });
    await closeApp(tester);
  });

  testWidgets('report what the AI wrote ($lang)', (tester) async {
    await openApp(tester, [RouteNames.home], lang: lang);
    await openPage(tester, RouteNames.battleResult, extra: battleWon);
    await tester.tap(find.byTooltip(l10n.aiReportButton));
    await settle(tester);
    final sheet = find.byType(AiReportSheet);
    final comment = find.descendant(
      of: sheet,
      matching: find.byType(EditableText),
    );
    await onEveryPhone(tester, (where) async {
      await scrollToAndTap(tester, comment);
      await openKeyboard(tester);
      expectInSight(tester, comment, '$where, keyboard open');
      await expectWithinReach(tester, [
        find.text(l10n.aiReportTitle),
        find.text(l10n.aiReportSend),
      ], '$where, keyboard open');
      expect(
        tester.getTopLeft(sheet).dy,
        greaterThanOrEqualTo(tester.view.padding.top),
        reason: '$where: under the clock',
      );
      FocusManager.instance.primaryFocus?.unfocus();
    });
    await closeApp(tester);
  });

  for (final (row, warning) in [
    (l10n.settingsDeleteAccount, l10n.settingsDeleteAccountConfirm),
    (l10n.settingsClearData, l10n.settingsClearDataConfirm),
    (l10n.settingsChangeRace, l10n.settingsChangeRaceConfirm),
  ]) {
    testWidgets(row, (tester) async {
      await openApp(tester, [RouteNames.settings], lang: lang);
      await scrollToAndTap(tester, find.text(row));
      expect(
        tester.testTextInput.isVisible,
        isFalse,
        reason: 'the keyboard would hide the warning on a small phone',
      );
      await onEveryPhone(tester, (where) async {
        await expectWithinReach(tester, [find.text(warning)], where);
        await expectUsableWithKeyboard(tester, [
          l10n.cancel,
          l10n.delete,
        ], where);
      });
      await closeApp(tester);
    });
  }

  testWidgets('save a strategy ($lang)', (tester) async {
    await openApp(tester, [
      RouteNames.home,
      '${RouteNames.battle}/scenario_001/normal',
    ], lang: lang);
    await tester.enterText(find.byType(TextField), 'Hold the ridge.');
    await scrollToAndTap(tester, find.text(l10n.battleSaveStrategy));
    await onEveryPhone(
      tester,
      (where) =>
          expectUsableWithKeyboard(tester, [l10n.cancel, l10n.save], where),
    );
    await closeApp(tester);
  });

  testWidgets('a new password ($lang)', (tester) async {
    await openApp(tester, [RouteNames.auth], lang: lang, signedIn: false);
    await scrollToAndTap(tester, find.text(l10n.authSignIn));
    await scrollToAndTap(tester, find.text(l10n.authForgotPassword));
    await onEveryPhone(tester, (where) async {
      await expectWithinReach(tester, [find.text(l10n.authResetIntro)], where);
      await expectUsableWithKeyboard(tester, [
        l10n.cancel,
        l10n.authResetSend,
      ], where);
    });
    await closeApp(tester);
  });
}
