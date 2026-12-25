// The card of the boss battles says what they need: the Warlord plan, for a
// player without it, and the tickets. Until 25 Dec 2026 it said neither, and
// the player heard about the plan only after writing and sending a strategy.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/app.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/game_mode_selection/game_mode_providers.dart';
import 'package:strategy_game/features/scenario_selection/screens/scenario_selection_screen.dart';
import 'package:strategy_game/services/battle_api/battle_api_service.dart';
import 'whole_app.dart';

const _path = [RouteNames.home, RouteNames.battleType];

void main() {
  final ja = lookupAppLocalizations(const Locale('ja'));

  /// The texts on the card [title].
  List<String> textsOnCard(WidgetTester tester, String title) {
    final card = find.ancestor(
      of: find.text(title),
      matching: find.byType(GestureDetector),
    );
    return tester
        .widgetList<Text>(
          find.descendant(of: card.first, matching: find.byType(Text)),
        )
        .map((text) => text.data!)
        .toList();
  }

  for (final (lang, plan) in const [
    ('ja', '覇王サブスクリプションが必要'),
    ('en', 'Requires Warlord subscription'),
  ]) {
    final l10n = lookupAppLocalizations(Locale(lang));

    for (final tier in ['free', 'sub500', 'sub1000']) {
      testWidgets('$tier: names the plan and the tickets ($lang)', (
        tester,
      ) async {
        await openApp(
          tester,
          _path,
          lang: lang,
          config: gameWithEveryType(),
          account: {'subscriptionTier': tier, 'isBossEnabled': false},
        );
        expect(textsOnCard(tester, l10n.battleTypeBoss), [
          l10n.battleTypeBoss,
          l10n.battleTypeBossBadge,
          l10n.battleTypeBossDesc,
          plan,
          '5',
        ]);
        expect(find.byIcon(Icons.lock), findsOneWidget);
        await closeApp(tester);
      });
    }

    testWidgets('with the plan: only the tickets ($lang)', (tester) async {
      await openApp(
        tester,
        _path,
        lang: lang,
        config: gameWithEveryType(),
        account: const {'subscriptionTier': 'sub3000', 'isBossEnabled': true},
      );
      expect(textsOnCard(tester, l10n.battleTypeBoss), [
        l10n.battleTypeBoss,
        l10n.battleTypeBossBadge,
        l10n.battleTypeBossDesc,
        '5',
      ]);
      expect(find.byIcon(Icons.lock), findsNothing);
      await closeApp(tester);
    });
  }

  testWidgets('the tickets are what the battle will cost', (tester) async {
    await openApp(
      tester,
      _path,
      config: gameWithEveryType(
        tickets: const {'practice': 0, 'boss': 7, 'claude': 4},
      ),
    );
    expect(textsOnCard(tester, ja.battleTypeBoss).last, '7');

    // The model picked last on the mode page also judges the boss battles.
    ProviderScope.containerOf(
      tester.element(find.byType(App)),
    ).read(selectedModelProvider.notifier).state = ModelChoice.claude;
    await settle(tester);
    expect(textsOnCard(tester, ja.battleTypeBoss).last, '4');
    await closeApp(tester);
  });

  testWidgets('a boss battle for nothing: no tickets on the card', (
    tester,
  ) async {
    await openApp(
      tester,
      _path,
      config: gameWithEveryType(tickets: const {'boss': 0}),
    );
    expect(
      textsOnCard(tester, ja.battleTypeBoss).last,
      ja.gameModeBossRequires,
    );
    await closeApp(tester);
  });

  testWidgets('without the plan its scenarios can still be looked at', (
    tester,
  ) async {
    await openApp(tester, _path, config: gameWithEveryType());
    await tester.tap(find.text(ja.battleTypeBoss));
    await settle(tester);
    expect(
      tester
          .widget<ScenarioSelectionScreen>(find.byType(ScenarioSelectionScreen))
          .battleType,
      'boss',
    );
    await closeApp(tester);
  });

  testWidgets('the other cards say nothing about it', (tester) async {
    await openApp(tester, _path, config: gameWithEveryType());
    for (final (title, badge, description) in [
      (
        ja.battleTypeStandard,
        ja.battleTypeSubModeBadge,
        ja.battleTypeStandardDesc,
      ),
      (
        ja.battleTypeHistory,
        ja.battleTypeHistoryBadge,
        ja.battleTypeHistoryDesc,
      ),
    ]) {
      expect(textsOnCard(tester, title), [title, badge, description]);
    }
    await closeApp(tester);
  });
}
