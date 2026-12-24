// A heading that is too long for its place gets smaller instead of ending in
// "…", but never too small to read.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/theme/app_text_styles.dart';
import 'package:strategy_game/core/widgets/one_line.dart';
import 'whole_app.dart';

void main() {
  setUpAll(loadAppFonts);

  /// Shows [text] in a place 200 points wide; returns the size of its letters
  /// on the screen and whether it ends in "…".
  Future<(double, bool)> show(
    WidgetTester tester,
    String text, {
    double textScale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 200,
              child: OneLine(text, style: AppTextStyles.headlineMedium),
            ),
          ),
        ),
      ),
    );
    final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
    final place = tester.getRect(find.text(text));
    expect(place.left, 0);
    expect(place.right, lessThan(200.1));
    final shrunk = place.height / paragraph.size.height;
    return (18 * textScale * shrunk, paragraph.didExceedMaxLines);
  }

  testWidgets('a short heading keeps its size', (tester) async {
    expect(await show(tester, 'Shop'), (18, false));
    final (size, cut) = await show(tester, 'Shop', textScale: 1.3);
    expect(size, closeTo(23.4, 0.01));
    expect(cut, isFalse);
  });

  testWidgets('a longer one gets smaller', (tester) async {
    for (final textScale in [1.0, 1.3]) {
      final (size, cut) = await show(
        tester,
        'The Heavy Bomber Armadas',
        textScale: textScale,
      );
      expect(size, inExclusiveRange(10, 18));
      expect(cut, isFalse);
    }
  });

  testWidgets('one that would be too small to read is cut', (tester) async {
    for (final textScale in [1.0, 1.3]) {
      final (size, cut) = await show(
        tester,
        'The Heavy Bomber Armadas and the Long Way Home',
        textScale: textScale,
      );
      expect(size, closeTo(10, 0.1));
      expect(cut, isTrue);
    }
  });
}
