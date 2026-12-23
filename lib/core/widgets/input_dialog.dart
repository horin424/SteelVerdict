import 'package:flutter/material.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// A window with a text field.
///
/// On a small phone, or one held sideways, the keyboard can leave less room
/// than the window needs. Then all of it scrolls, and its end shows first: the
/// field and the buttons.
class InputDialog extends StatelessWidget {
  const InputDialog({
    super.key,
    required this.title,
    required this.content,
    required this.buttons,
    this.shape,
  });

  final String title;

  /// What stands between the title and the buttons, the field last.
  final List<Widget> content;

  final List<Widget> buttons;

  /// The theme's when null.
  final ShapeBorder? shape;

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // Flutter's own dialog follows the keyboard a moment late, and the field,
    // scrolled into view by then, slips out of sight again. So the window is
    // moved here instead.
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: MediaQuery.removeViewInsets(
        context: context,
        removeBottom: true,
        child: AlertDialog(
          backgroundColor: AppColors.navyMid,
          shape: shape,
          insetPadding: EdgeInsets.symmetric(
            horizontal: 40,
            vertical: keyboard > 0 ? 8 : 24,
          ),
          contentPadding: EdgeInsets.zero,
          content: SingleChildScrollView(
            reverse: keyboard > 0,
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTextStyles.headlineSmall),
                const SizedBox(height: 16),
                ...content,
                const SizedBox(height: 24),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: OverflowBar(
                    spacing: 8,
                    overflowAlignment: OverflowBarAlignment.end,
                    children: buttons,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
