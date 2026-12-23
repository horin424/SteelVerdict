// 「もっと見る」 has to be there whenever a description is cut. With larger text,
// and in some Japanese descriptions with normal text, it was missing: the lines
// were counted with other letters than the ones shown.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/core/widgets/expandable_description.dart';
import 'whole_app.dart';

void main() {
  setUpAll(loadAppFonts);

  for (final (lang, text) in const [
    ('ja', 'ゾンビがあふれた終末の世界。飢え、病、狂気、略奪者が迫るなか、あなたの種族は何日生き延びられるか。結末は、常に死。'),
    (
      'en',
      'A dying world overrun by zombies. As hunger, disease, madness, and '
          'raiders close in, how many days can your race survive? There is only '
          'one ending: death.',
    ),
  ]) {
    final l10n = lookupAppLocalizations(Locale(lang));

    testWidgets('a cut description can be opened ($lang)', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 900);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);

      Future<void> show(double width) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme,
            locale: Locale(lang),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: width,
                  child: ExpandableDescription(text: text),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
      }

      bool isCut() => tester
          .renderObject<RenderParagraph>(find.text(text))
          .didExceedMaxLines;

      for (final (scale, bold) in [
        (1.0, false),
        (1.0, true),
        (1.3, false),
        (2.0, false),
      ]) {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(boldText: bold);
        final cut = <bool>{};
        for (var width = 150.0; width < 900; width += 7) {
          await show(width);
          expect(
            find.text(l10n.readMore).evaluate().isNotEmpty,
            isCut(),
            reason:
                'text x $scale${bold ? ', bold' : ''} on $width points: '
                'cut is ${isCut()}',
          );
          cut.add(isCut());
        }
        expect(cut, {true, false}, reason: 'both have to occur');
      }

      await show(200);
      await tester.tap(find.text(l10n.readMore));
      await tester.pump();
      expect(isCut(), isFalse);
      await tester.tap(find.text(l10n.showLess));
      await tester.pump();
      expect(isCut(), isTrue);
    });
  }
}
