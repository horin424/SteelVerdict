import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/utils/validators.dart';
import '../auth_providers.dart';

/// 「パスワードを忘れた方」 on the sign-in form: Firebase mails a link to a page
/// where the player sets a new password.
///
/// Firebase doesn't tell the app whether the address has an account, so the
/// text after sending says "if". Closed with 「閉じる」 after sending, the dialog
/// returns the address.
class PasswordResetDialog extends ConsumerStatefulWidget {
  const PasswordResetDialog({super.key, this.email = ''});

  /// What is typed in the sign-in form's email field.
  final String email;

  @override
  ConsumerState<PasswordResetDialog> createState() => _PasswordResetDialogState();
}

class _PasswordResetDialogState extends ConsumerState<PasswordResetDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _emailController = TextEditingController(text: widget.email);
  bool _sending = false;
  PasswordResetResult? _problem;
  String? _sentTo;

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _sending = true;
      _problem = null;
    });
    final email = _emailController.text.trim();
    final result = await ref.read(authControllerProvider.notifier).sendPasswordReset(
          email,
          languageCode: Localizations.localeOf(context).languageCode,
        );
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (result == PasswordResetResult.sent) {
        _sentTo = email;
      } else {
        _problem = result;
      }
    });
  }

  String _problemText(AppLocalizations l10n, PasswordResetResult problem) {
    switch (problem) {
      case PasswordResetResult.invalidEmail:
        return l10n.authErrInvalidEmail;
      case PasswordResetResult.tooMany:
        return l10n.authResetTooMany;
      case PasswordResetResult.sent:
      case PasswordResetResult.failed:
        return l10n.authResetFailed;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final sentTo = _sentTo;
    final problem = _problem;

    return AlertDialog(
      backgroundColor: AppColors.navyMid,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      scrollable: true,
      title: Text(l10n.authResetTitle, style: AppTextStyles.headlineSmall),
      content: sentTo != null
          ? Text(l10n.authResetSent(sentTo), style: AppTextStyles.bodyMedium)
          : Form(
              key: _formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.authResetIntro, style: AppTextStyles.bodyMedium),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _emailController,
                    enabled: !_sending,
                    autofocus: widget.email.isEmpty,
                    autocorrect: false,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.send,
                    style: AppTextStyles.bodyMedium,
                    decoration: InputDecoration(
                      labelText: l10n.authEmail,
                      errorMaxLines: 3,
                    ),
                    validator: (v) => Validators.validateEmail(v, l10n: l10n),
                    onFieldSubmitted: (_) => _send(),
                  ),
                  if (problem != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _problemText(l10n, problem),
                      style: AppTextStyles.bodySmall.copyWith(color: AppColors.warRedBright),
                    ),
                  ],
                ],
              ),
            ),
      actions: [
        if (sentTo != null)
          TextButton(
            onPressed: () => Navigator.pop(context, sentTo),
            child: Text(l10n.close),
          )
        else ...[
          TextButton(
            onPressed: _sending ? null : () => Navigator.pop(context),
            child: Text(l10n.cancel),
          ),
          TextButton(
            onPressed: _sending ? null : _send,
            child: _sending
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.authResetSend, style: const TextStyle(color: AppColors.goldAccent)),
          ),
        ],
      ],
    );
  }
}
