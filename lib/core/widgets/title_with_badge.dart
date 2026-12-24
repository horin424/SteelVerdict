import 'package:flutter/material.dart';
import '../theme/app_text_styles.dart';

/// The title of a coloured card with its small label, such as 「VS AI」. Where
/// the card has no room for both side by side, the label goes below the title.
class TitleWithBadge extends StatelessWidget {
  const TitleWithBadge({
    super.key,
    required this.title,
    required this.badge,
    required this.badgeColor,
  });

  final String title;
  final String badge;
  final Color badgeColor;

  @override
  Widget build(BuildContext context) {
    final text = Text(
      title,
      style: AppTextStyles.headlineSmall.copyWith(
        color: Colors.white,
        fontSize: 18,
      ),
    );
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // A title too long for the card goes on in a second line after a space.
        // A Japanese title has none and would break inside a word, such as
        // 「シングルプレイヤ / ー」: it gets smaller instead.
        if (title.contains(' '))
          text
        else
          FittedBox(fit: BoxFit.scaleDown, child: text),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: badgeColor.withValues(alpha: 0.3),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: badgeColor.withValues(alpha: 0.6)),
          ),
          child: Text(
            badge,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 9,
              fontWeight: FontWeight.bold,
              letterSpacing: 1,
            ),
          ),
        ),
      ],
    );
  }
}
