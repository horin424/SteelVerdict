// Every page of the app on small phones, on phones held sideways and with
// larger text: no label may run past the edge of its card, and no heading may
// end in "…". In English, 「4 MODES」 stuck out of its card on an iPhone SE, and
// half of 「VS AI」 was gone on the smallest phones. The greeting of every
// English guest read "Hello, Anonymous Comman…" on an iPhone SE.
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'whole_app.dart';

/// The tests, in [lang]. Each language has a test file of its own, so that both
/// run at the same time.
void testSmallScreens(String lang) {
  const subscriber = {
    'subscriptionTier': 'sub3000',
    'isBossEnabled': true,
    'ticketCount': 1234,
    'totalWins': 157,
    'totalLosses': 218,
  };
  // The world whose stats have the longest names, with a scenario that has the
  // longest title of the live game in each language.
  final airWar = GameConfigModel.fromJson({
    'worldviews': {
      '1830_fantasy': {
        'title': 'Aces High',
        'titleJa': '制空戦',
        'stats': [
          'durability',
          'maneuverability',
          'maxSpeed',
          'firepower',
          'maxAltitude',
          'acceleration',
        ],
        'statDescriptions': {
          'maneuverability': {'en': 'Turn rate.', 'ja': '旋回性能。'},
        },
      },
    },
    'scenarios': {
      'aces_005': {
        'title': 'The Heavy Bomber Armadas',
        'titleJa': 'バトル・オブ・ブリテン',
        'worldviewKey': '1830_fantasy',
        'difficulty': 3,
        'isFree': true,
        'isUnlocked': true,
      },
    },
  });

  setUpAll(loadAppFonts);

  final l10n = lookupAppLocalizations(Locale(lang));

  void testPage(
    String name,
    List<String> path, {
    bool signedIn = true,
    bool hasRace = true,
    Map<String, dynamic> account = const {},
    GameConfigModel? config,
    String? chronicle,
    List<String> oneLine = const [],
    Future<void> Function(WidgetTester tester)? then,
  }) {
    testWidgets('$name ($lang)', (tester) async {
      await openApp(
        tester,
        path,
        lang: lang,
        signedIn: signedIn,
        hasRace: hasRace,
        account: account,
        config: config,
        chronicle: chronicle,
      );
      await then?.call(tester);
      await onEveryPhone(tester, (where) async {
        final seen = <String>{};
        await scrollThrough(tester, () {
          expectNoOverflow(tester, where);
          expectNothingCut(tester, where);
          for (final text in oneLine) {
            if (find.text(text).evaluate().isEmpty) continue;
            expectOneLine(tester, text, where);
            seen.add(text);
          }
        });
        expect(seen, oneLine.toSet(), reason: '$where: seen on the page');
      });
      await closeApp(tester);
    });
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await settle(tester);
  }

  testWidgets('the bar below, with the largest text ($lang)', (tester) async {
    const phone = Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 3.1;
    await openApp(tester, [RouteNames.gameHub], size: phone, lang: lang);
    for (final label in [l10n.navHome, l10n.navGame, l10n.navProfile]) {
      // The bar comes after the page: its title may be the same word.
      final text = find.text(label).last;
      final paragraph = tester.renderObject<RenderParagraph>(text);
      expect(paragraph.didExceedMaxLines, isFalse, reason: '$label is cut');
      final place = tester.getRect(text);
      expect(place.top, greaterThan(phone.height - 60), reason: label);
      expect(place.bottom, lessThan(phone.height), reason: label);
    }
    await closeApp(tester);
  });

  testPage('welcome', [RouteNames.auth], signedIn: false);
  testPage(
    'sign in',
    [RouteNames.auth],
    signedIn: false,
    then: (tester) => tap(tester, l10n.authSignIn),
  );
  testPage(
    'register',
    [RouteNames.auth],
    signedIn: false,
    then: (tester) => tap(tester, l10n.authSignUpEmail),
  );
  testPage(
    'home',
    [RouteNames.home],
    oneLine: [l10n.homeHello(l10n.anonymousCommander)],
  );
  testPage('home of a subscriber', [RouteNames.home], account: subscriber);
  testPage('game', [RouteNames.gameHub]);
  testPage('game without a race', [RouteNames.gameHub], hasRace: false);
  testPage('profile', [RouteNames.settings]);
  testPage('profile without a race', [RouteNames.settings], hasRace: false);
  testPage('profile of a subscriber', [
    RouteNames.settings,
  ], account: subscriber);
  testPage(
    'battle types',
    [RouteNames.home, RouteNames.battleType],
    config: gameWithEveryType(),
    // The card with the most on it is there.
    then: (tester) async =>
        expect(find.text(l10n.gameModeBossRequires), findsOneWidget),
  );
  for (final (name, page) in [
    ('scenarios', '${RouteNames.scenarios}/standard'),
    ('modes', '${RouteNames.gameModeSelection}/scenario_001'),
    ('battle', '${RouteNames.battle}/scenario_001/normal'),
    ('worlds', RouteNames.worldSetting),
    ('history', RouteNames.warHistory),
    ('help', RouteNames.helpCenter),
    ('link the account', RouteNames.accountLink),
  ]) {
    testPage(name, [RouteNames.home, page]);
  }
  testPage(
    'shop',
    [RouteNames.home, RouteNames.shop],
    oneLine: [
      l10n.subscriptionCommander,
      l10n.subscriptionGeneral,
      l10n.subscriptionWarlord,
    ],
  );
  testPage(
    'a new race',
    [RouteNames.home, RouteNames.raceCreation],
    hasRace: false,
    config: airWar,
  );
  testPage('the longest title', [
    RouteNames.home,
    '${RouteNames.battle}/aces_005/normal',
  ], config: airWar);
  testPage(
    'result',
    [RouteNames.home],
    oneLine: [l10n.save, l10n.battlePlayAgain],
    then: (tester) =>
        openPage(tester, RouteNames.battleResult, extra: battleWon),
  );
  testPage(
    'a battle of the history',
    [RouteNames.home, RouteNames.warHistory],
    then: (tester) => openPage(
      tester,
      RouteNames.warHistoryDetail,
      extra: const {'recordId': 'b1'},
    ),
  );
  testPage(
    'a battle with a chronicle',
    [RouteNames.home, RouteNames.warHistory],
    chronicle: lang == 'ja'
        ? '夜明け前、王国の丘に霧が降りた。\n\n――誰も、退かなかった。'
        : 'Before dawn, fog came down on the hill.\n\nNobody fell back.',
    then: (tester) => openPage(
      tester,
      RouteNames.warHistoryDetail,
      extra: const {'recordId': 'b1'},
    ),
  );
}
