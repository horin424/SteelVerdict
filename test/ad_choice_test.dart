// An ad or a ticket: before every third practice battle and while a tabletop
// battle is being judged, the player chooses to watch an ad or to skip it for
// one ticket. Both choices have to be readable; the second was very faint
// (2.1 to 1).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_colors.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/features/battle/widgets/general_staff_overlay.dart';

import 'battle_screen_test.dart' show closeBattle, sendStrategy, settle;
import 'contrast.dart';

const _choices = {
  'ja': ['広告を見る（無料）', 'スキップ（チケット-1）'],
  'en': ['Watch Ad (Free)', 'Skip (-1 ticket)'],
};

Widget _app(String lang, Widget screen) => MaterialApp(
  theme: AppTheme.darkTheme,
  locale: Locale(lang),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: screen,
);

void _expectReadable(WidgetTester tester, String lang, Color behind) {
  for (final choice in _choices[lang]!) {
    final style = tester
        .renderObject<RenderParagraph>(find.text(choice))
        .text
        .style!;
    expect(contrast(style.color!, behind), greaterThanOrEqualTo(4.5));
    expect(style.fontSize, greaterThanOrEqualTo(12));
  }
}

void main() {
  for (final lang in _choices.keys) {
    testWidgets('before a practice battle ($lang)', (tester) async {
      await sendStrategy(tester, lang, 'practice', practiceBattlesBefore: 2);
      final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      _expectReadable(tester, lang, dialog.backgroundColor!);
    });

    for (final size in const [Size(390, 844), Size(320, 568)]) {
      testWidgets(
        'while a tabletop battle is judged ($lang, ${size.width.toInt()})',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final chosen = <int>[];
          await tester.pumpWidget(
            _app(
              lang,
              GeneralStaffOverlay(
                isVisible: true,
                onWatchAd: () async => chosen.add(0),
                onSkip: () => chosen.add(1),
              ),
            ),
          );
          await settle(tester);

          _expectReadable(tester, lang, AppColors.darkBackground);
          for (final choice in _choices[lang]!) {
            await tester.tap(find.text(choice));
          }
          expect(chosen, [0, 1]);

          await closeBattle(tester);
        },
      );
    }
  }
}
