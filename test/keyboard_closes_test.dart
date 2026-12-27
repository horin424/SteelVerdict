// Writing a strategy: a slide with the finger closes the keyboard. The keyboard
// of an iPhone has no key for that where a text may have several lines, and it
// lies over the button that sends the strategy. On a small phone a long
// strategy fills all the space above the keyboard, so the slide has to work on
// the text as well as beside it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'whole_app.dart';

const _path = [RouteNames.home, '${RouteNames.battle}/scenario_001/normal'];

void main() {
  final field = find.byType(TextField);
  bool keyboard(WidgetTester tester) => tester.testTextInput.isVisible;

  for (final (lang, line) in const [
    ('ja', '丘の上に弓兵を置いて敵を待つ。'),
    ('en', 'Hold the ridge until dawn.'),
  ]) {
    final l10n = lookupAppLocalizations(Locale(lang));
    final send = find.widgetWithText(ElevatedButton, l10n.battleSubmit);

    /// Writes [strategy] on every upright phone, with normal and larger text.
    /// Then a finger touches the page near its title, in the middle and near
    /// the keyboard, and [slide] moves it.
    Future<void> write(
      WidgetTester tester,
      String strategy,
      Future<void> Function(Offset finger) slide,
    ) async {
      await openApp(tester, _path, lang: lang);
      for (final MapEntry(key: phone, value: size) in phones.entries) {
        if (size.width > size.height) continue; // the app stays upright
        for (final text in [1.0, 1.3]) {
          for (final place in [0.15, 0.5, 0.85]) {
            final where = '$phone, text x $text, touched at $place';
            tester.platformDispatcher.textScaleFactorTestValue = text;
            holdPhone(tester, size);
            await tester.enterText(field, '');
            await settle(tester);

            await tester.ensureVisible(field);
            await tester.tap(field);
            await tester.pump();
            await openKeyboard(tester);
            await tester.enterText(field, strategy);
            await settle(tester);
            // The page and the text move by themselves to show the cursor. That
            // alone must not close the keyboard.
            expect(keyboard(tester), isTrue, reason: where);
            expect(send.hitTestable(), findsNothing, reason: where);

            final top = tester.getRect(find.byType(AppBar)).bottom;
            final bottom = size.height - tester.view.viewInsets.bottom;
            await slide(Offset(size.width / 2, top + (bottom - top) * place));
            await settle(tester);
            expect(keyboard(tester), isFalse, reason: where);

            // The phone takes its keyboard away: the strategy is still there,
            // and the button can be pressed.
            holdPhone(tester, size);
            await settle(tester);
            expect(tester.widget<TextField>(field).controller!.text, strategy);
            await tester.ensureVisible(send);
            await settle(tester);
            expectInSight(tester, send, where);
          }
        }
      }
      await closeApp(tester);
    }

    for (final (length, strategy) in [
      ('short', line),
      ('long', List.filled(30, line).join('\n')),
    ]) {
      for (final (way, move) in const [
        ('up', Offset(0, -120)),
        ('down', Offset(0, 120)),
      ]) {
        testWidgets(
          'a slide $way closes the keyboard ($lang, $length strategy)',
          (tester) => write(
            tester,
            strategy,
            (finger) => tester.dragFrom(finger, move),
          ),
          variant: TargetPlatformVariant.only(TargetPlatform.iOS),
        );
      }

      // On Android nothing moves where the page or the text has come to its
      // end, so there it takes the other way.
      testWidgets(
        'a slide up or down closes the keyboard ($lang, $length strategy)',
        (tester) => write(tester, strategy, (finger) async {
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
