// The three windows on the profile page that delete something for good. Nothing
// goes before the player has typed the word, nor when they change their mind,
// and each window deletes only what it says.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'whole_app.dart';

void main() {
  for (final lang in ['ja', 'en']) {
    final l10n = lookupAppLocalizations(Locale(lang));

    for (final (row, expected) in [
      (l10n.settingsDeleteAccount, ['account', 'all saved data']),
      (l10n.settingsClearData, ['all saved data']),
      (l10n.settingsChangeRace, ['race of 1830_fantasy']),
    ]) {
      testWidgets(row, (tester) async {
        final deleted = <String>[];
        await openApp(
          tester,
          [RouteNames.settings],
          lang: lang,
          deleted: deleted,
        );
        final window = find.byType(AlertDialog);
        final field = find.descendant(
          of: window,
          matching: find.byType(TextField),
        );
        final cancel = find.widgetWithText(TextButton, l10n.cancel);
        final delete = find.widgetWithText(TextButton, l10n.delete);
        bool canDelete() => tester.widget<TextButton>(delete).onPressed != null;

        Future<void> open() async {
          await tester.ensureVisible(find.text(row));
          await tester.pump();
          await tester.tap(find.text(row));
          await settle(tester);
          expect(window, findsOneWidget);
          expect(canDelete(), isFalse);
        }

        await open();
        await tester.enterText(field, 'x');
        await tester.pump();
        expect(canDelete(), isFalse);
        await tester.tap(cancel);
        await settle(tester);
        expect(window, findsNothing);

        // Typed, but closed with a tap beside the window.
        await open();
        await tester.enterText(field, l10n.deleteConfirmWord);
        await tester.pump();
        expect(canDelete(), isTrue);
        await tester.tapAt(const Offset(10, 100));
        await settle(tester);
        expect(window, findsNothing);
        expect(deleted, isEmpty);

        await open();
        await tester.enterText(field, l10n.deleteConfirmWord);
        await tester.pump();
        await tester.tap(delete);
        await settle(tester);
        expect(window, findsNothing);
        expect(deleted, expected);

        await closeApp(tester);
      });
    }
  }
}
