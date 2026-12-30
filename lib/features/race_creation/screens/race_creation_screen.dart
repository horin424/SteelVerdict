import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/one_line.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/constants/route_names.dart';
import '../../../core/widgets/primary_button.dart';
import '../../../core/widgets/error_snackbar.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/utils/stat_names.dart';
import '../race_creation_providers.dart';
import '../widgets/stat_allocator_tile.dart';
import '../widgets/points_remaining_indicator.dart';
import '../widgets/race_name_field.dart';
import '../../../core/utils/error_messages.dart';
import '../../../core/widgets/expandable_description.dart';

class RaceCreationScreen extends ConsumerWidget {
  final bool redirectToBattle;
  const RaceCreationScreen({super.key, this.redirectToBattle = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(raceCreationControllerProvider);
    final controller = ref.read(raceCreationControllerProvider.notifier);
    final worldview = ref.watch(activeWorldviewProvider);
    final locale = Localizations.localeOf(context).languageCode;

    return Scaffold(
      backgroundColor: AppColors.darkBackground,
      appBar: AppBar(
        title: OneLine.pageTitle(l10n.raceCreationTitle),
      ),
      body: SingleChildScrollView(
        // As on the strategy page: an iPhone's keyboard has no key that closes it
        // for a text of several lines.
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // World info
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.navyMid,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.raceCreationWorld(worldview.localizedTitle(locale)),
                    style: AppTextStyles.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  ExpandableDescription(
                    text: worldview.localizedDescription(locale),
                    collapsedMaxLines: 2,
                    style: AppTextStyles.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Race name field
            RaceNameField(
              initialValue: state.raceName,
              onChanged: controller.setRaceName,
            ),
            const SizedBox(height: 12),

            // Overview field
            Text(l10n.raceOverviewLabel, style: AppTextStyles.labelLarge),
            const SizedBox(height: 6),
            Container(
              decoration: BoxDecoration(
                color: AppColors.navyMid,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.borderColor),
              ),
              child: TextField(
                maxLines: 3,
                minLines: 2,
                maxLength: 200,
                style: AppTextStyles.bodySmall,
                onChanged: controller.setOverview,
                decoration: InputDecoration(
                  hintText: l10n.raceOverviewHint,
                  hintStyle: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.textMuted,
                  ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.all(12),
                  counterStyle: AppTextStyles.labelSmall,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Points remaining indicator
            PointsRemainingIndicator(
              used: state.totalPoints,
              total: state.maxPoints,
            ),
            const SizedBox(height: 16),

            // Stat allocation
            Text(l10n.raceAllocateStats, style: AppTextStyles.headlineSmall),
            const SizedBox(height: 8),
            ...worldview.stats.map((stat) {
              final description = worldview.getStatDescription(stat, locale);
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: StatAllocatorTile(
                  statKey: stat,
                  statLabel: localizedStatName(stat, l10n),
                  description: description,
                  value: state.stats[stat] ?? 0,
                  maxValue: AppConstants.maxPointsPerStat,
                  canIncrement:
                      state.remainingPoints > 0 &&
                      (state.stats[stat] ?? 0) < AppConstants.maxPointsPerStat,
                  onIncrement: () => controller.incrementStat(stat),
                  onDecrement: () => controller.decrementStat(stat),
                ),
              );
            }),

            const SizedBox(height: 24),

            // Error message
            if (state.errorMessage != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                  localizedError(state.errorMessage!, l10n),
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.warRedBright,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),

            // Confirm button
            PrimaryButton(
              label: l10n.raceCreationConfirm,
              isLoading: state.isSaving,
              onPressed: state.isValid
                  ? () async {
                      final success = await controller.saveRace();
                      if (success && context.mounted) {
                        ErrorSnackbar.showSuccess(
                          context,
                          l10n.raceCreationSuccess,
                        );
                        if (redirectToBattle) {
                          // World was already chosen; go straight to battle type.
                          // Returning to worldSetting re-checked hasRace and,
                          // when worldviewKey was empty, sent players back here.
                          context.go(RouteNames.battleType);
                        } else {
                          context.go(RouteNames.home);
                        }
                      } else if (context.mounted &&
                          state.errorMessage != null) {
                        ErrorSnackbar.showError(context, localizedError(state.errorMessage!, l10n));
                      }
                    }
                  : null,
              width: double.infinity,
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}


/// The world's description, collapsed to two lines with a control to open it.
///
/// It was previously clamped to two lines with no way past the ellipsis, which
/// is the "cannot read the description to the end" the client reported. It is
/// not expanded outright because this same field is also the system prompt sent
/// to the AI, so on some worlds it runs to several screens of instructions -
/// dropping all of that into the header would bury the form underneath it.
///
/// Note this makes the prompt text fully readable rather than partly readable.
/// Separating the player-facing description from the AI prompt is the actual
/// fix for that, and needs a data-model change plus someone to write the
/// descriptions.
class _WorldviewDescription extends StatefulWidget {
  final String text;
  const _WorldviewDescription({required this.text});

  @override
  State<_WorldviewDescription> createState() => _WorldviewDescriptionState();
}

class _WorldviewDescriptionState extends State<_WorldviewDescription> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textScaler = MediaQuery.textScalerOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Only offer the control when there is something behind the ellipsis.
        // Measured with the same scaler the Text below will use, so a large
        // system font size does not make this disagree with what is rendered.
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: AppTextStyles.bodySmall),
          maxLines: 2,
          textScaler: textScaler,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: constraints.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              style: AppTextStyles.bodySmall,
              maxLines: _expanded ? null : 2,
              overflow: _expanded ? TextOverflow.clip : TextOverflow.ellipsis,
            ),
            if (overflows)
              GestureDetector(
                onTap: () => setState(() => _expanded = !_expanded),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _expanded ? l10n.commonShowLess : l10n.commonReadMore,
                    style: AppTextStyles.labelMedium.copyWith(
                      color: AppColors.goldAccent,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
