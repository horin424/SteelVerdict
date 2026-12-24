import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../shop_providers.dart';

/// Says that the store gave no prices, with a button that asks it again. Takes
/// no room while they are there or on their way.
class NoPricesNote extends ConsumerWidget {
  const NoPricesNote({super.key, required this.margin});

  final EdgeInsets margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    // While the store is asked again, the last answer stays.
    final products = ref.watch(productsProvider);
    if (products.valueOrNull?.isEmpty != true) return const SizedBox.shrink();
    return Container(
      margin: margin,
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.cardBackground,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.warRedBright),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline,
            color: AppColors.warRedBright,
            size: 20,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.shopNoPrices,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.parchmentLight,
              ),
            ),
          ),
          TextButton(
            onPressed: products.isLoading
                ? null
                : () => ref.invalidate(productsProvider),
            child: Text(l10n.retry),
          ),
        ],
      ),
    );
  }
}
