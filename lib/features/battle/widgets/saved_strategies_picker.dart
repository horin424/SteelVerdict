import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../features/splash/splash_providers.dart';

/// The player's saved strategies, to load one or to delete it.
class SavedStrategiesPicker extends ConsumerStatefulWidget {
  final ValueChanged<String> onSelected;

  const SavedStrategiesPicker({super.key, required this.onSelected});

  static Future<void> show(BuildContext context, {required ValueChanged<String> onSelected}) {
    return showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.navyMid,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: AppColors.borderColor),
      ),
      builder: (ctx) => UncontrolledProviderScope(
        container: ProviderScope.containerOf(context),
        child: DraggableScrollableSheet(
          initialChildSize: 0.6,
          maxChildSize: 0.9,
          minChildSize: 0.3,
          expand: false,
          builder: (_, controller) => SavedStrategiesPicker(onSelected: onSelected),
        ),
      ),
    );
  }

  @override
  ConsumerState<SavedStrategiesPicker> createState() => _SavedStrategiesPickerState();
}

class _SavedStrategiesPickerState extends ConsumerState<SavedStrategiesPicker> {
  Future<void> _delete(String name) async {
    final l10n = AppLocalizations.of(context)!;
    final storageService = ref.read(hiveStorageServiceProvider);
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.navyMid,
        scrollable: true, // A long name on a phone held sideways.
        title: Text(l10n.savedStrategyDeleteConfirm, style: AppTextStyles.headlineSmall),
        content: Text(name, style: AppTextStyles.bodyMedium),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete, style: const TextStyle(color: AppColors.warRedLight)),
          ),
        ],
      ),
    );
    if (sure != true) return;
    await storageService.deleteStrategy(name);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final storageService = ref.read(hiveStorageServiceProvider);
    final strategies = storageService.getStrategies();

    return Column(
      children: [
        Container(
          margin: const EdgeInsets.only(top: 12),
          width: 40,
          height: 4,
          decoration: BoxDecoration(
            color: AppColors.borderColor,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Text(AppLocalizations.of(context)!.savedStrategiesTitle, style: AppTextStyles.headlineMedium),
              ),
              const SizedBox(width: 12),
              Text(AppLocalizations.of(context)!.savedStrategiesCount(strategies.length), style: AppTextStyles.bodySmall),
            ],
          ),
        ),
        const Divider(color: AppColors.divider),
        if (strategies.isEmpty)
          Expanded(
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.history_edu_outlined, color: AppColors.textMuted, size: 48),
                  const SizedBox(height: 16),
                  Text(AppLocalizations.of(context)!.savedStrategiesEmpty, style: AppTextStyles.bodyMedium),
                ],
              ),
            ),
          )
        else
          Expanded(
            child: ListView.builder(
              itemCount: strategies.length,
              itemBuilder: (context, index) {
                final entry = strategies[index];
                return ListTile(
                  title: Text(entry.key, style: AppTextStyles.labelLarge),
                  subtitle: Text(
                    entry.value.length > 100
                        ? '${entry.value.substring(0, 100)}...'
                        : entry.value,
                    style: AppTextStyles.bodySmall,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.textSecondary),
                        tooltip: AppLocalizations.of(context)!.delete,
                        onPressed: () => _delete(entry.key),
                      ),
                      const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.goldAccent),
                    ],
                  ),
                  onTap: () {
                    widget.onSelected(entry.value);
                    Navigator.pop(context);
                  },
                );
              },
            ),
          ),
      ],
    );
  }
}
