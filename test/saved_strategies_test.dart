// The list of saved strategies: each one can be deleted. Until 25 Dec 2026 a
// player without a plan, who may keep one, had no way to make room for another
// except deleting all data of the app.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/battle/widgets/saved_strategies_picker.dart';
import 'whole_app.dart';

const _path = [RouteNames.home, '${RouteNames.battle}/scenario_001/normal'];

void main() {
  for (final lang in ['ja', 'en']) {
    final l10n = lookupAppLocalizations(Locale(lang));
    final window = find.byType(AlertDialog);
    final list = find.byType(SavedStrategiesPicker);

    Future<void> tap(WidgetTester tester, Finder widget) async {
      await tester.ensureVisible(widget);
      await tester.pump();
      await tester.tap(widget);
      await settle(tester);
    }

    Future<void> openList(WidgetTester tester) async {
      await tap(tester, find.text(l10n.battleLoadSaved));
      expect(list, findsOneWidget);
    }

    Finder deleteButton(String name) => find.descendant(
      of: find.widgetWithText(ListTile, name),
      matching: find.byTooltip(l10n.delete),
    );
    Finder inWindow(String text) =>
        find.descendant(of: window, matching: find.text(text));

    testWidgets('delete one: the app asks first ($lang)', (tester) async {
      final saved = {
        'Ridge': 'Hold the ridge.',
        'Ford': 'Close the ford.',
        'Night': 'Attack at night.',
      };
      await openApp(tester, _path, lang: lang, strategies: saved);
      await openList(tester);
      expect(find.text(l10n.savedStrategiesCount(3)), findsOneWidget);

      Future<void> ask() async {
        await tap(tester, deleteButton('Ford'));
        expect(inWindow(l10n.savedStrategyDeleteConfirm), findsOneWidget);
        expect(inWindow('Ford'), findsOneWidget);
      }

      await ask();
      await tap(tester, inWindow(l10n.cancel));
      expect(window, findsNothing);
      await ask();
      await tester.tapAt(const Offset(10, 100)); // beside the window
      await settle(tester);
      expect(window, findsNothing);
      expect(saved, hasLength(3));

      await ask();
      await tap(tester, inWindow(l10n.delete));
      expect(window, findsNothing);
      expect(saved.keys, ['Ridge', 'Night']);
      // The list stays open and shows what is left.
      expect(find.text('Ford'), findsNothing);
      expect(find.text('Night'), findsOneWidget);
      expect(find.text(l10n.savedStrategiesCount(2)), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('a player without a plan makes room for another ($lang)', (
      tester,
    ) async {
      final saved = {'Ridge': 'Hold the ridge.'};
      await openApp(tester, _path, lang: lang, strategies: saved);
      await tester.enterText(find.byType(TextField), 'Close the ford.');
      final save = find.text(l10n.battleSaveStrategy);
      await tap(tester, save);
      expect(find.text(l10n.battleSaveStrategyLimitReached), findsOneWidget);

      await openList(tester);
      await tap(tester, deleteButton('Ridge'));
      await tap(tester, inWindow(l10n.delete));
      expect(saved, isEmpty);
      expect(find.text(l10n.savedStrategiesEmpty), findsOneWidget);
      Navigator.pop(tester.element(list));
      await settle(tester);

      await tap(tester, save);
      expect(window, findsOneWidget);
      await tester.enterText(
        find.descendant(of: window, matching: find.byType(TextField)),
        'Ford',
      );
      await tester.pump();
      await tap(tester, inWindow(l10n.save));
      expect(saved, {'Ford': 'Close the ford.'});
      await closeApp(tester);
    });

    testWidgets('a tap beside the button loads it, as before ($lang)', (
      tester,
    ) async {
      final saved = {'Ridge': 'Hold the ridge.'};
      await openApp(tester, _path, lang: lang, strategies: saved);
      await openList(tester);
      await tap(tester, find.text('Ridge'));
      expect(list, findsNothing);
      expect(window, findsNothing);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Hold the ridge.',
      );
      expect(saved, hasLength(1));
      await closeApp(tester);
    });
  }
}
