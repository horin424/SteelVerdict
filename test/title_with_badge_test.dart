// The title of a coloured card and its label, such as 「VS AI」, on cards of
// every width: the label stands beside the title, or below it where the card has
// no room, and a Japanese title is never broken inside a word.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/core/widgets/title_with_badge.dart';
import 'whole_app.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final title in ['シングルプレイヤー', 'Single Player']) {
    testWidgets(title, (tester) async {
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      for (final scale in [1.0, 1.3]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        final places = <String>{};
        for (var width = 100.0; width < 400; width += 5) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.darkTheme,
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    child: TitleWithBadge(
                      title: title,
                      badge: 'VS AI',
                      badgeColor: Colors.blue,
                    ),
                  ),
                ),
              ),
            ),
          );
          final where = 'text x $scale on $width points';
          final titleRect = tester.getRect(find.text(title));
          final badgeRect = tester.getRect(find.text('VS AI'));
          expect(titleRect.right, lessThanOrEqualTo(width), reason: where);
          expect(badgeRect.right, lessThanOrEqualTo(width), reason: where);
          expect(titleRect.overlaps(badgeRect), isFalse, reason: where);
          places.add(badgeRect.left > titleRect.right ? 'beside' : 'below');

          final text = tester.renderObject<RenderParagraph>(find.text(title));
          final oneLine = text.getMaxIntrinsicHeight(double.infinity);
          if (!title.contains(' ')) {
            expect(text.size.height, oneLine, reason: '$where: broken');
          }
        }
        expect(places, {'beside', 'below'}, reason: 'both have to occur');
      }
    });
  }
}
