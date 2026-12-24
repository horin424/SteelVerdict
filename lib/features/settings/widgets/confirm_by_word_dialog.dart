import 'package:flutter/material.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/input_dialog.dart';

/// Asks the player to type 「削除」 before something is deleted for good.
///
/// The keyboard opens when they tap the field, not by itself: on a small phone
/// it would hide the warning before they have read it.
class ConfirmByWordDialog extends StatefulWidget {
  const ConfirmByWordDialog({
    super.key,
    required this.title,
    required this.warning,
  });

  final String title;

  /// What will be lost, above the field.
  final List<Widget> warning;

  /// Whether the player typed the word and pressed 「削除」.
  static Future<bool> show(
    BuildContext context, {
    required String title,
    required List<Widget> warning,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => ConfirmByWordDialog(title: title, warning: warning),
    );
    return confirmed ?? false;
  }

  @override
  State<ConfirmByWordDialog> createState() => _ConfirmByWordDialogState();
}

class _ConfirmByWordDialogState extends State<ConfirmByWordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final typed = _controller.text == l10n.deleteConfirmWord;
    return InputDialog(
      title: widget.title,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      content: [
        ...widget.warning,
        TextField(
          controller: _controller,
          style: AppTextStyles.bodySmall,
          decoration: InputDecoration(
            hintText: l10n.deleteConfirmHint,
            hintMaxLines: 3,
            hintStyle: AppTextStyles.bodySmall.copyWith(
              color: AppColors.textMuted,
            ),
            enabledBorder: const OutlineInputBorder(
              borderSide: BorderSide(color: AppColors.textMuted),
            ),
            focusedBorder: const OutlineInputBorder(
              borderSide: BorderSide(color: AppColors.defeatRed),
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
      buttons: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel, style: AppTextStyles.labelMedium),
        ),
        TextButton(
          onPressed: typed ? () => Navigator.pop(context, true) : null,
          child: Text(
            l10n.delete,
            style: AppTextStyles.labelMedium.copyWith(
              color: typed ? AppColors.defeatRed : AppColors.textMuted,
            ),
          ),
        ),
      ],
    );
  }
}
