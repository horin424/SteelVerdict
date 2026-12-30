// Writing a strategy or describing a race: a slide with the finger closes the
// keyboard. The keyboard of an iPhone has no key for that where a text may have
// several lines, and it lies over the button below. On a small phone a long
// strategy fills all the space above the keyboard, so the slide has to work on
// the text as well as beside it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'whole_app.dart';

void main() {
  // The race page has a second field above it, for the name.
  final field = find.byType(TextField).last;
  bool keyboard(WidgetTester tester) => tester.testTextInput.isVisible;
  EditableTextState writing(WidgetTester tester) => tester.state(
    find.descendant(of: field, matching: find.byType(EditableText)),
  );
  Offset cursor(WidgetTester tester) {
    final EditableTextState(:renderEditable, :textEditingValue) = writing(
      tester,
    );
    final end = textEditingValue.selection.extent;
    return renderEditable.localToGlobal(
      renderEditable.getLocalRectForCaret(end).center,
    );
  }

  for (final (lang, line, lines) in const [
    ('ja', '丘の上に弓兵を置いて敵を待つ。', 12),
    ('en', 'Hold the ridge until dawn.', 7),
  ]) {
    final l10n = lookupAppLocalizations(Locale(lang));

    // A race may be described in 200 signs.
    for (final (page, route, label, most) in [
      (
        'strategy',
        '${RouteNames.battle}/scenario_001/normal',
        l10n.battleSubmit,
        30,
      ),
      ('race', RouteNames.raceCreation, l10n.raceCreationConfirm, lines),
    ]) {
      final button = find.widgetWithText(ElevatedButton, label);

      /// Writes [text] on every upright phone, with normal and larger letters.
      /// Then a finger touches the page near its title, in the middle and near
      /// the keyboard, and [slide] moves it. It starts beside the cursor: on the
      /// cursor it would move the cursor, and the keyboard has to stay.
      Future<void> write(
        WidgetTester tester,
        String text,
        Future<void> Function(Offset finger) slide,
      ) async {
        await openApp(tester, [RouteNames.home, route], lang: lang);
        for (final MapEntry(key: phone, value: size) in phones.entries) {
          if (size.width > size.height) continue; // the app stays upright
          for (final letters in [1.0, 1.3]) {
            for (final place in [0.15, 0.5, 0.85]) {
              final where = '$phone, letters x $letters, touched at $place';
              tester.platformDispatcher.textScaleFactorTestValue = letters;
              holdPhone(tester, size);
              await tester.enterText(field, '');
              await settle(tester);

              await tester.ensureVisible(field);
              await tester.tap(field);
              await tester.pump();
              await openKeyboard(tester);
              await tester.enterText(field, text);
              await settle(tester);
              // The page and the text move by themselves to show the cursor.
              // That alone must not close the keyboard.
              expect(keyboard(tester), isTrue, reason: where);
              expect(button.hitTestable(), findsNothing, reason: where);

              final top = tester.getRect(find.byType(AppBar)).bottom;
              final bottom = size.height - tester.view.viewInsets.bottom;
              final middle = size.width / 2;
              final beside = (cursor(tester).dx - middle).abs() < 60 ? 90 : 0;
              await slide(
                Offset(middle - beside, top + (bottom - top) * place),
              );
              await settle(tester);
              expect(keyboard(tester), isFalse, reason: where);

              // The phone takes its keyboard away: the text is still there, and
              // the button can be pressed.
              holdPhone(tester, size);
              await settle(tester);
              expect(writing(tester).textEditingValue.text, text);
              await tester.ensureVisible(button);
              await settle(tester);
              expectInSight(tester, button, where);
            }
          }
        }
        await closeApp(tester);
      }

      for (final (length, text) in [
        ('short', line),
        ('long', List.filled(most, line).join('\n')),
      ]) {
        for (final (way, move) in const [
          ('up', Offset(0, -120)),
          ('down', Offset(0, 120)),
        ]) {
          testWidgets(
            '$page: a slide $way closes the keyboard ($lang, $length text)',
            (tester) =>
                write(tester, text, (finger) => tester.dragFrom(finger, move)),
            variant: TargetPlatformVariant.only(TargetPlatform.iOS),
          );
        }

        // On Android nothing moves where the page or the text has come to its
        // end, so there it takes the other way.
        testWidgets(
          '$page: a slide up or down closes it ($lang, $length text)',
          (tester) => write(tester, text, (finger) async {
            await tester.dragFrom(finger, const Offset(0, -120));
            await settle(tester);
            if (keyboard(tester)) {
              await tester.dragFrom(finger, const Offset(0, 120));
            }
          }),
          variant: TargetPlatformVariant.only(TargetPlatform.android),
        );
      }
    }
  }
}
