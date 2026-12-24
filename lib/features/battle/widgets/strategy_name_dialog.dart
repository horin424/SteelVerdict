import 'package:flutter/material.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/input_dialog.dart';

/// Asks under which name a strategy is saved. 「保存」 can be pressed once there
/// is one.
class StrategyNameDialog extends StatefulWidget {
  const StrategyNameDialog({super.key});

  /// The name, or null when the player closed the window without saving.
  static Future<String?> show(BuildContext context) => showDialog<String>(
    context: context,
    builder: (_) => const StrategyNameDialog(),
  );

  @override
  State<StrategyNameDialog> createState() => _StrategyNameDialogState();
}

class _StrategyNameDialogState extends State<StrategyNameDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final name = _controller.text.trim();
    return InputDialog(
      title: l10n.battleSaveStrategyDialogTitle,
      content: [
        TextField(
          controller: _controller,
          autofocus: true,
          // The name is the phone storage key, which has a byte limit
          // (LocalDataKeys.maxKeyBytes); 40 characters fit with room to spare.
          maxLength: 40,
          style: AppTextStyles.bodyMedium,
          decoration: InputDecoration(
            hintText: l10n.battleSaveStrategyNameHint,
            hintMaxLines: 3,
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
      buttons: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        TextButton(
          onPressed: name.isEmpty ? null : () => Navigator.pop(context, name),
          child: Text(l10n.save),
        ),
      ],
    );
  }
}
