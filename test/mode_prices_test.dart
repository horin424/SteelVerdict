// The mode page names the price of a battle three times: on the card of each
// mode, in the box at the top and on the start button. All three must say what
// the server charges. Until 27 Dec 2026 the card had a sum of its own: with
// Claude picked, the tabletop card asked for 3 tickets, though that mode is
// free and always runs on Gemini.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/app.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/widgets/primary_button.dart';
import 'package:strategy_game/features/game_mode_selection/game_mode_providers.dart';
import 'package:strategy_game/features/game_mode_selection/widgets/game_mode_card.dart';
import 'package:strategy_game/services/battle_api/battle_api_service.dart';
import 'whole_app.dart';

/// What submitBattle.ts charges.
int charged(String mode, ModelChoice model, Map<String, int> prices) =>
    switch (mode) {
      'practice' || 'tabletop' => prices['practice']!,
      _ when model == ModelChoice.claude => prices['claude'] ?? 3,
      _ => prices[mode]!,
    };

void main() {
  for (final (which, prices) in const [
    (
      'the live prices',
      {'practice': 0, 'tabletop': 0, 'normal': 1, 'epic': 3, 'boss': 5},
    ),
    // Each one different, so that none can be taken for another.
    (
      'other prices',
      {'practice': 2, 'tabletop': 9, 'normal': 4, 'epic': 6, 'claude': 7},
    ),
  ]) {
    for (final model in ModelChoice.values) {
      for (final lang in ['ja', 'en']) {
        testWidgets('$which with ${model.name} ($lang)', (tester) async {
          await openApp(
            tester,
            [RouteNames.home, '${RouteNames.gameModeSelection}/standard_001'],
            size: const Size(390, 1200),
            lang: lang,
            config: gameWithEveryType(tickets: prices),
            account: const {'subscriptionTier': 'sub500'},
          );
          final app = ProviderScope.containerOf(
            tester.element(find.byType(App)),
          );
          app.read(selectedModelProvider.notifier).state = model;
          await settle(tester);

          final cards = find.byType(GameModeCard);
          final modes = [
            for (final card in tester.widgetList<GameModeCard>(cards))
              card.modeKey,
          ];
          expect(modes, ['practice', 'normal', 'tabletop', 'epic']);

          List<String> textsIn(Finder place) => [
            for (final text in tester.widgetList<Text>(
              find.descendant(of: place, matching: find.byType(Text)),
            ))
              text.data!,
          ];
          final boxAtTheTop = find
              .ancestor(
                of: find.byWidgetPredicate(
                  (w) =>
                      w is Icon &&
                      w.icon == Icons.confirmation_number &&
                      w.size == 14,
                ),
                matching: find.byType(Row),
              )
              .first;

          final free = lookupAppLocalizations(Locale(lang)).gameModeFree;
          for (final (i, mode) in modes.indexed) {
            final price = charged(mode, model, prices);
            final shown = price == 0 ? free : '$price';
            expect(textsIn(cards.at(i)).last, shown, reason: 'card of $mode');

            await tester.tap(cards.at(i));
            await settle(tester);
            expect(app.read(selectedGameModeProvider), mode);
            expect(textsIn(boxAtTheTop), [shown], reason: 'at the top: $mode');
            expect(
              textsIn(find.byType(PrimaryButton)).last,
              '$price',
              reason: 'start button for $mode',
            );
          }
          await closeApp(tester);
        });
      }
    }
  }
}
