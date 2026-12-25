// An ad or a ticket: before every third practice battle the player chooses to
// watch an ad or to skip it for one ticket. Both choices have to be readable;
// the second was very faint (2.1 to 1). While a tabletop battle is being judged
// there is only the ad: the battle goes on by itself, so a skip there cost a
// ticket for nothing (until 25 Dec 2026).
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

void _expectReadable(
  WidgetTester tester,
  Iterable<String> choices,
  Color behind,
) {
  for (final choice in choices) {
    final style = tester
        .renderObject<RenderParagraph>(find.text(choice))
        .text
        .style!;
    expect(contrast(style.color!, behind), greaterThanOrEqualTo(4.5));
    expect(style.fontSize, greaterThanOrEqualTo(12));
  }
}

void main() {
  for (final MapEntry(key: lang, value: choices) in _choices.entries) {
    testWidgets('before a practice battle ($lang)', (tester) async {
      await sendStrategy(tester, lang, 'practice', practiceBattlesBefore: 2);
      final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      _expectReadable(tester, choices, dialog.backgroundColor!);
    });

    for (final size in const [Size(390, 844), Size(320, 568)]) {
      testWidgets(
        'while a tabletop battle is judged ($lang, ${size.width.toInt()})',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          var watched = 0;
          await tester.pumpWidget(
            _app(
              lang,
              GeneralStaffOverlay(
                isVisible: true,
                onWatchAd: () async => watched++,
              ),
            ),
          );
          await settle(tester);

          final [watch, skip] = choices;
          _expectReadable(tester, [watch], AppColors.darkBackground);
          expect(find.text(skip), findsNothing);
          await tester.tap(find.text(watch));
          expect(watched, 1);

          await closeBattle(tester);
        },
      );
    }
  }
}
