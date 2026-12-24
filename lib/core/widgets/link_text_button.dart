import 'package:flutter/material.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';
import '../utils/legal_links.dart';
import 'error_snackbar.dart';

/// Opens [url] outside the app, a page of the website at the player's language.
/// The player is told when that doesn't work.
Future<void> openLink(BuildContext context, String url) async {
  final language = Localizations.localeOf(context).languageCode;
  final opened = await LegalLinks.open(LegalLinks.inLanguage(url, language));
  if (!opened && context.mounted) {
    ErrorSnackbar.showError(context, AppLocalizations.of(context)!.linkOpenFailed);
  }
}

/// A small underlined link that opens [url] outside the app.
class LinkTextButton extends StatelessWidget {
  const LinkTextButton({super.key, required this.label, required this.url, this.style});

  final String label;
  final String url;

  /// The size of the text around it; the smallest one if not given.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: () => openLink(context, url),
      style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 8)),
      child: Text(
        label,
        style: (style ?? AppTextStyles.labelSmall).copyWith(
          color: AppColors.goldAccent,
          decoration: TextDecoration.underline,
          decorationColor: AppColors.goldAccent,
        ),
      ),
    );
  }
}
