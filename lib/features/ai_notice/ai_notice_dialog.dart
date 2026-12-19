import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/l10n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_text_styles.dart';
import '../../core/utils/legal_links.dart';
import '../../core/widgets/link_text_button.dart';
import '../splash/splash_providers.dart';

/// The notice before the player's text first goes to an AI company.
///
/// Apple's App Review Guideline 5.1.2(i): an app must say clearly when personal
/// data is shared with a third-party AI, and get permission first. A battle
/// sends the strategy and the race's name and stats (submitBattle); a war
/// chronicle also sends the battle's result and the start of its report
/// (generateWarHistory). Both go through our server to Google (Gemini) or
/// Anthropic (Claude). No account data is sent.
///
/// The answer is kept on the phone, like the language. Raise [aiNoticeVersion]
/// when what is sent, or to whom, changes: the notice then shows again.
const int aiNoticeVersion = 1;

/// The phone setting that holds the version the player agreed to.
const String aiNoticeSettingKey = 'ai_notice_version';

/// Whether the player has agreed to the current notice on this phone.
bool aiNoticeAccepted(WidgetRef ref) {
  final saved = ref.read(hiveStorageServiceProvider).getSetting(aiNoticeSettingKey);
  return saved is int && saved >= aiNoticeVersion;
}

/// Shows the notice unless the player has agreed already. True when the AI
/// request may go ahead; false after 「キャンセル」, when nothing may be sent.
Future<bool> ensureAiNoticeAccepted(BuildContext context, WidgetRef ref) async {
  if (aiNoticeAccepted(ref)) return true;
  final agreed = await showDialog<bool>(
    context: context,
    builder: (_) => const AiNoticeDialog(askForConsent: true),
  );
  if (agreed != true) return false;
  await ref.read(hiveStorageServiceProvider).saveSetting(aiNoticeSettingKey, aiNoticeVersion);
  return true;
}

/// The same notice to read again (Profile tab), with 「閉じる」 only.
Future<void> showAiNotice(BuildContext context) => showDialog<void>(
      context: context,
      builder: (_) => const AiNoticeDialog(askForConsent: false),
    );

class AiNoticeDialog extends StatelessWidget {
  const AiNoticeDialog({super.key, required this.askForConsent});

  /// Before an AI request: 「キャンセル」 and 「同意して続ける」.
  /// Read again from the Profile tab: 「閉じる」.
  final bool askForConsent;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final bullet = Localizations.localeOf(context).languageCode == 'ja' ? '・' : '• ';

    Widget item(String text) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(bullet, style: AppTextStyles.bodyMedium),
              Expanded(child: Text(text, style: AppTextStyles.bodyMedium)),
            ],
          ),
        );

    return AlertDialog(
      backgroundColor: AppColors.navyMid,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(l10n.aiNoticeTitle, style: AppTextStyles.headlineSmall),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.aiNoticeIntro, style: AppTextStyles.bodyMedium),
            const SizedBox(height: 6),
            item(l10n.aiNoticeSentTo),
            item(l10n.aiNoticeWhatIsSent),
            item(l10n.aiNoticeChronicle),
            item(l10n.aiNoticeNotSent),
            const SizedBox(height: 14),
            Text(l10n.aiNoticeAdvice, style: AppTextStyles.bodyMedium),
            const SizedBox(height: 4),
            LinkTextButton(label: l10n.settingsPrivacyPolicy, url: LegalLinks.privacyPolicy),
          ],
        ),
      ),
      actions: [
        if (askForConsent) ...[
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.aiNoticeAgree, style: const TextStyle(color: AppColors.goldAccent)),
          ),
        ] else
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.close),
          ),
      ],
    );
  }
}
