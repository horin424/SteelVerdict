// The history names every kind of battle: a battle of the history puzzle was
// called 「ノーマル」 / "Normal" in the list and on its own page.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'whole_app.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final lang in ['ja', 'en']) {
    final l10n = lookupAppLocalizations(Locale(lang));

    testWidgets('names the kind of battle ($lang)', (tester) async {
      await openApp(tester, [
        RouteNames.home,
        RouteNames.warHistory,
      ], lang: lang);
      for (final kind in [
        l10n.gameModeNormal,
        l10n.gameModeTabletop,
        l10n.gameModeHistoryPuzzle,
      ]) {
        expect(find.text(kind), findsOneWidget);
      }

      for (final (id, kind) in [
        ('b1', l10n.gameModeNormal),
        ('b2', l10n.gameModeTabletop),
        ('b3', l10n.gameModeHistoryPuzzle),
      ]) {
        await openPage(
          tester,
          RouteNames.warHistoryDetail,
          extra: {'recordId': id},
        );
        expect(find.textContaining('$kind • '), findsOneWidget);
      }
      await closeApp(tester);
    });
  }
}
