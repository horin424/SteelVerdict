import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/utils/mode_names.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/one_line.dart';
import '../../../core/constants/route_names.dart';
import '../../../core/utils/validators.dart';
import '../../../core/widgets/error_snackbar.dart';
import '../../../features/auth/auth_providers.dart';
import '../../../features/scenario_selection/scenario_providers.dart';
import '../../../features/splash/splash_providers.dart';
import '../../../models/user_model.dart';
import '../battle_providers.dart';
import '../../../services/sound/sound_service.dart';
import '../../../services/sound/sound_service_provider.dart';
import '../widgets/strategy_input_field.dart';
import '../widgets/strategy_name_dialog.dart';
import '../widgets/saved_strategies_picker.dart';
import '../widgets/battle_stats_summary.dart';
import '../widgets/general_staff_overlay.dart';
import '../../../core/utils/error_messages.dart';
import '../../../features/ai_notice/ai_notice_dialog.dart';

class BattleScreen extends ConsumerStatefulWidget {
  final String scenarioId;
  final String gameMode;

  const BattleScreen({
    super.key,
    required this.scenarioId,
    required this.gameMode,
  });

  @override
  ConsumerState<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends ConsumerState<BattleScreen> {
  final _strategyController = TextEditingController();
  late final SoundService _sound;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    // Kept here because ref can't be used any more in dispose().
    _sound = ref.read(soundServiceProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sound.playBgm('bgm_battle.mp3');
    });
  }

  /// The battle is left: with Back, or from the result screen on top of it.
  @override
  void dispose() {
    _strategyController.dispose();
    _sound.stopSfx(); // the rest of the victory sound
    _sound.playBgm('bgm_home.mp3');
    super.dispose();
  }

  Future<void> _saveCurrentStrategy() async {
    final l10n = AppLocalizations.of(context)!;
    final text = _strategyController.text.trim();
    if (text.isEmpty) {
      ErrorSnackbar.showError(context, l10n.battleSaveStrategyEmpty);
      return;
    }

    // Check tier limit
    final storageService = ref.read(hiveStorageServiceProvider);
    final existing = storageService.getStrategies();
    final userAsync = ref.read(currentUserModelProvider);
    final tier = userAsync.valueOrNull?.subscriptionTier;
    final limit = tier == null || tier == SubscriptionTier.free
        ? 1
        : tier == SubscriptionTier.sub500
            ? 3
            : null; // null = unlimited

    if (limit != null && existing.length >= limit) {
      ErrorSnackbar.showError(context, l10n.battleSaveStrategyLimitReached);
      return;
    }

    final name = await StrategyNameDialog.show(context);
    if (name == null) return;
    await storageService.saveStrategy(name, text);
    if (mounted) ErrorSnackbar.showSuccess(context, l10n.battleSaveStrategySuccess);
  }

  Future<void> _submit() async {
    final error = Validators.validateStrategyText(_strategyController.text, l10n: AppLocalizations.of(context));
    if (error != null) {
      setState(() => _validationError = error);
      return;
    }
    setState(() => _validationError = null);
    // Nothing goes to the AI before the player has agreed (Apple 5.1.2(i)).
    if (!await ensureAiNoticeAccepted(context, ref) || !mounted) return;
    await _runBattle(_strategyController.text);
  }

  Future<void> _runBattle(String strategy) async {
    final l10n = AppLocalizations.of(context)!;
    final controller = ref.read(battleControllerProvider.notifier);
    final result = await controller.submitBattle(
      scenarioId: widget.scenarioId,
      gameMode: widget.gameMode,
      strategy: strategy,
    );

    if (!mounted) return;

    final state = ref.read(battleControllerProvider);

    if (result != null) {
      context.push(
        RouteNames.battleResult,
        extra: {
          'reportText': result.reportText,
          'outcome': result.outcome,
          'shortSummary': result.shortSummary,
          'scenarioId': widget.scenarioId,
          'gameMode': widget.gameMode,
          // Sent with a report of the AI output (the 「報告」 button), for context.
          'strategy': strategy,
          if (result.survivalDays != null) 'survivalDays': result.survivalDays,
          if (result.winRate != null) 'winRate': result.winRate,
          if (result.worldviewKey != null) 'worldviewKey': result.worldviewKey,
        },
      );
    } else if (state.showAdChoice) {
      // Practice mode ad choice — show dialog
      _showAdChoiceDialog(strategy);
    } else if (state.errorMessage != null) {
      // The `else { msg = raw; }` this replaces is how English error strings
      // reached Japanese players: any code the chain did not know was printed
      // verbatim. The shared resolver covers every code in one place.
      ErrorSnackbar.showError(
        context,
        localizedError(state.errorMessage!, l10n),
      );
    }
  }

  void _showAdChoiceDialog(String strategy) {
    final l10n = AppLocalizations.of(context)!;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.navyMid,
        title: Text(l10n.practiceAdPrompt, style: AppTextStyles.headlineSmall),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.play_circle_outline, color: AppColors.goldAccent),
            label: Text(l10n.watchAdFree),
            onPressed: () async {
              Navigator.pop(ctx);
              await ref.read(battleControllerProvider.notifier).watchPracticeAd();
              if (mounted) await _runBattle(strategy);
            },
          ),
          TextButton.icon(
            icon: const Icon(Icons.skip_next_outlined, color: AppColors.textSecondary),
            label: Text(l10n.skipAdCost, style: const TextStyle(color: AppColors.textSecondary)),
            onPressed: () async {
              Navigator.pop(ctx);
              final skipped = await ref.read(battleControllerProvider.notifier).skipPracticeAd();
              if (!mounted) return;
              if (skipped) {
                await _runBattle(strategy);
              } else {
                ErrorSnackbar.showError(context, l10n.skipAdNoTickets);
              }
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final battleState = ref.watch(battleControllerProvider);
    final race = ref.watch(currentRaceProvider);
    final scenarios = ref.watch(scenariosProvider);
    final scenario = scenarios.where((s) => s.scenarioId == widget.scenarioId).firstOrNull;

    final lang = Localizations.localeOf(context).languageCode;

    return Stack(
      children: [
        Scaffold(
          backgroundColor: AppColors.darkBackground,
          appBar: AppBar(
            title: OneLine.pageTitle(scenario?.localizedTitle(lang) ?? l10n.battleTitle),
          ),
          body: SingleChildScrollView(
            // An iPhone's keyboard has no key that closes it for a text of several
            // lines, and it covers the button below. So a slide closes it.
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Scenario info
                if (scenario != null)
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
                          l10n.battleEnemyLabel(scenario.localizedEnemyName(lang)),
                          style: AppTextStyles.headlineSmall.copyWith(
                            color: AppColors.warRedLight,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          scenario.localizedCommanderDefinition(lang),
                          style: AppTextStyles.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          l10n.battleModeLabel(localizedModeName(widget.gameMode, l10n)),
                          style: AppTextStyles.labelSmall,
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 12),

                // Race stats
                if (race != null)
                  BattleStatsSummary(
                    raceName: race.raceName,
                    stats: race.stats,
                  ),
                const SizedBox(height: 16),

                // Strategy input
                StrategyInputField(
                  controller: _strategyController,
                  errorText: _validationError,
                  enabled: !battleState.isSubmitting,
                ),
                const SizedBox(height: 8),

                // Load / Save saved strategies
                Wrap(
                  children: [
                    TextButton.icon(
                      onPressed: () {
                        SavedStrategiesPicker.show(
                          context,
                          onSelected: (text) {
                            _strategyController.text = text;
                          },
                        );
                      },
                      icon: const Icon(Icons.folder_open_outlined, size: 16),
                      label: Text(l10n.battleLoadSaved),
                    ),
                    TextButton.icon(
                      onPressed: _saveCurrentStrategy,
                      icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                      label: Text(l10n.battleSaveStrategy),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Submit button
                ElevatedButton(
                  onPressed: battleState.isSubmitting ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: battleState.isSubmitting
                      ? const CircularProgressIndicator()
                      : Text(
                          l10n.battleSubmit,
                          style: AppTextStyles.labelLarge.copyWith(
                            color: AppColors.inkBrown,
                          ),
                        ),
                ),
                const SizedBox(height: 32),
              ],
            ),
          ),
        ),
        // Animated overlay for tabletop mode with the Watch Ad button
        GeneralStaffOverlay(
          isVisible: battleState.isSubmitting && widget.gameMode == 'tabletop',
          onWatchAd: widget.gameMode == 'tabletop'
              ? () => ref.read(battleControllerProvider.notifier).watchTabletopAd()
              : null,
        ),
      ],
    );
  }
}
