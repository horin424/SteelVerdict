import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

/// The worlds of the game in a row that moves sideways, the chosen one always
/// in sight.
class WorldRow extends StatefulWidget {
  const WorldRow({
    super.key,
    required this.titles,
    required this.selectedKey,
    required this.onSelect,
  });

  /// The title of each world, by its key.
  final Map<String, String> titles;
  final String selectedKey;
  final ValueChanged<String> onSelect;

  @override
  State<WorldRow> createState() => _WorldRowState();
}

class _WorldRowState extends State<WorldRow> {
  final _row = ScrollController();
  final _chips = <String, GlobalKey>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Again when the phone is turned or its text size changes.
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    _showChosen(Duration.zero);
  }

  @override
  void didUpdateWidget(WorldRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedKey != widget.selectedKey ||
        !mapEquals(oldWidget.titles, widget.titles)) {
      _showChosen(const Duration(milliseconds: 200));
    }
  }

  @override
  void dispose() {
    _row.dispose();
    super.dispose();
  }

  void _showChosen(Duration duration) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final chip = _chips[widget.selectedKey]?.currentContext;
      if (chip == null) return;
      // Not Scrollable.ensureVisible: that would move the whole page as well.
      _row.position.ensureVisible(
        chip.findRenderObject()!,
        alignment: 0.5,
        duration: duration,
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 38,
      child: SingleChildScrollView(
        controller: _row,
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            for (final MapEntry(:key, value: title) in widget.titles.entries)
              GestureDetector(
                key: _chips.putIfAbsent(key, GlobalKey.new),
                onTap: () => widget.onSelect(key),
                child: _chip(title, isSelected: key == widget.selectedKey),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String title, {required bool isSelected}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: isSelected
            ? AppColors.goldAccent.withValues(alpha: 0.15)
            : AppColors.navyMid,
        borderRadius: BorderRadius.circular(19),
        border: Border.all(
          color: isSelected ? AppColors.goldAccent : AppColors.borderSubtle,
          width: isSelected ? 1.5 : 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.public,
            size: 13,
            color: isSelected ? AppColors.goldAccent : AppColors.textMuted,
          ),
          const SizedBox(width: 6),
          Text(
            title,
            style: TextStyle(
              fontSize: 12,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              color: isSelected
                  ? AppColors.goldAccent
                  : AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
