// A touch on a Japanese chronicle could close the app. Its text is justified,
// and the font draws a long dash (two signs) as one joined sign. Where a line
// ended in it, a touch on the stretched end of that line stopped Flutter's text
// engine, and the whole app with it (Flutter 3.41.9, seen on 23 Dec 2026).
//
// Should it come back, the first tests don't fail as usual: the test program
// itself ends, and this file "did not complete".
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'whole_app.dart';

/// The long dash is written with one of two signs. The AI uses both.
const dashes = ['\u2015\u2015', '\u2014\u2014'];

/// From a real battle.
String chronicleWith(String dash) =>
    '板を叩く音が止まらない。ドアの隙間から冷たい外気が流れ込み、'
    '私の体温を奪っていく。誰か、助けてくれ。$dashいや、もう誰もいない。';

void main() {
  setUpAll(loadAppFonts);

  final chronicle = chronicleWith(dashes.first);
  final text = find.text(chronicle);

  /// Opens the page of a battle with this [chronicle]. On this phone with this
  /// text size, a line of it ends in the long dash.
  Future<void> openChronicle(WidgetTester tester, String chronicle) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    await openApp(
      tester,
      [RouteNames.home, RouteNames.warHistory],
      size: const Size(375, 667),
      chronicle: chronicle,
    );
    await openPage(
      tester,
      RouteNames.warHistoryDetail,
      extra: const {'recordId': 'b1'},
    );
    await tester.ensureVisible(find.text(chronicle));
    await tester.pump();
  }

  for (final dash in dashes) {
    final code = dash.codeUnitAt(0).toRadixString(16);
    testWidgets('a touch at the end of any line is safe ($code)', (
      tester,
    ) async {
      final chronicle = chronicleWith(dash);
      final text = find.text(chronicle);
      await openChronicle(tester, chronicle);
      final paragraph = tester.renderObject<RenderParagraph>(text);
      expect(paragraph.textAlign, TextAlign.justify);

      Rect sign(int at) => paragraph
          .getBoxesForSelection(
            TextSelection(baseOffset: at, extentOffset: at + 1),
          )
          .single
          .toRect();
      final start = chronicle.indexOf(dash);
      final lineEnd = sign(start + 1);
      expect(
        sign(start + 2).top,
        greaterThan(lineEnd.top),
        reason: 'a line has to end in the dash, or this test checks nothing',
      );

      for (var i = 0; i < chronicle.length; i++) {
        final y = sign(i).center.dy;
        for (var x = paragraph.size.width; x > lineEnd.left; x -= 0.5) {
          await tester.tapAt(paragraph.localToGlobal(Offset(x, y)));
        }
        // On to the next line.
        while (i + 1 < chronicle.length && sign(i + 1).center.dy == y) {
          i++;
        }
      }
      await settle(tester);
      expect(text, findsOneWidget);
      await closeApp(tester);
    });
  }

  testWidgets('a finger on it still scrolls the page', (tester) async {
    await openChronicle(tester, chronicle);
    final before = tester.getTopLeft(text).dy;
    await tester.dragFrom(tester.getCenter(text), const Offset(0, 120));
    await settle(tester);
    expect(tester.getTopLeft(text).dy, greaterThan(before + 80));
    await closeApp(tester);
  });

  testWidgets('the screen reader still reads it', (tester) async {
    final reader = tester.ensureSemantics();
    await openChronicle(tester, chronicle);
    expect(tester.getSemantics(text).label, contains(chronicle));
    reader.dispose();
    await closeApp(tester);
  });
}
