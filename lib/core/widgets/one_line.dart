import 'dart:math';
import 'package:flutter/material.dart';
import '../theme/app_text_styles.dart';

/// A heading in one line. Where there isn't room for it, it gets smaller, down
/// to 10 points; only a longer one still ends in "…".
class OneLine extends StatelessWidget {
  const OneLine(this.text, {super.key, required this.style})
    : alignment = Alignment.centerLeft;

  /// The title of a page, in the bar at the top.
  OneLine.pageTitle(this.text, {super.key})
    : style = AppTextStyles.headlineMedium,
      alignment = Alignment.center;

  final String text;
  final TextStyle style;
  final Alignment alignment;

  static const _smallest = 10.0;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.textScalerOf(context).scale(style.fontSize!);
    return LayoutBuilder(
      builder: (context, room) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: room.maxWidth * max(1, size / _smallest),
          ),
          child: Text(
            text,
            style: style,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
