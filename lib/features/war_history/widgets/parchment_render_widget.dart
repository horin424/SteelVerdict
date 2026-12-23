import 'package:flutter/material.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';

final _japaneseChar = RegExp(r'[\u3040-\u30FF\u3400-\u9FFF]');
final _latinLetter = RegExp(r'[A-Za-z]');

/// Japanese is set justified, as before; English is set flush left, because
/// justified English opens wide gaps between the words (seen 8 Dec 2026).
///
/// Decided by the text itself, not the app's language, so a chronicle written
/// before a language switch still reads right. Counting letters keeps a
/// Japanese race name in an English chronicle from turning it justified.
@visibleForTesting
TextAlign chronicleTextAlign(String text) {
  final japanese = _japaneseChar.allMatches(text).length;
  final latin = _latinLetter.allMatches(text).length;
  return japanese > latin ? TextAlign.justify : TextAlign.start;
}

class ParchmentRenderWidget extends StatelessWidget {
  final GlobalKey repaintKey;
  final String title;
  final String narrative;
  final String outcome;
  final DateTime date;

  const ParchmentRenderWidget({
    super.key,
    required this.repaintKey,
    required this.title,
    required this.narrative,
    required this.outcome,
    required this.date,
  });

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      key: repaintKey,
      child: Container(
        width: 600,
        padding: const EdgeInsets.all(40),
        decoration: const BoxDecoration(
          color: AppColors.parchmentLight,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header decoration
            Row(
              children: [
                Expanded(child: _Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: const Icon(Icons.shield, color: AppColors.inkBrown, size: 24),
                ),
                Expanded(child: _Divider()),
              ],
            ),
            const SizedBox(height: 16),

            // Title
            Text(
              title,
              style: AppTextStyles.headlineLarge.copyWith(
                color: AppColors.inkBrown,
                fontFamily: 'CinzelDecorative',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),

            // Date
            Text(
              // Baked into the PNG a player shares, so it has to follow the
              // app language like the footer two lines below already does.
              AppLocalizations.of(context)!.parchmentYearOfBattles(date.year.toString()),
              style: AppTextStyles.labelMedium.copyWith(
                color: AppColors.inkBrownLight,
                fontStyle: FontStyle.italic,
              ),
            ),
            const SizedBox(height: 24),

            // Outcome
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              decoration: BoxDecoration(
                border: Border.all(color: AppColors.inkBrown, width: 1.5),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                outcome.toUpperCase(),
                style: AppTextStyles.headlineSmall.copyWith(
                  color: AppColors.inkBrown,
                  letterSpacing: 4,
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Narrative. It takes no touches: where a justified line ends in a
            // long dash (two signs, drawn as one), a touch on the end of that
            // line stops Flutter's text engine, and the whole app with it
            // (Flutter 3.41.9, 23 Dec 2026). Nothing in it can be tapped, and a
            // finger on it still scrolls the page.
            IgnorePointer(
              child: Text(
                narrative,
                style: AppTextStyles.battleReport,
                textAlign: chronicleTextAlign(narrative),
              ),
            ),
            const SizedBox(height: 24),

            // Footer
            Row(
              children: [
                Expanded(child: _Divider()),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text(
                    AppLocalizations.of(context)!.parchmentFooter,
                    style: AppTextStyles.labelSmall.copyWith(color: AppColors.inkBrownLight),
                  ),
                ),
                Expanded(child: _Divider()),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      height: 1,
      color: AppColors.inkBrownLight,
    );
  }
}
