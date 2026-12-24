import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_text_styles.dart';
import '../../../core/widgets/one_line.dart';
import '../../../core/constants/route_names.dart';
import '../../../core/widgets/error_snackbar.dart';
import '../widgets/battle_report_display.dart';
import '../../reports/ai_report_sheet.dart';
import '../../../services/sound/sound_service_provider.dart';

class BattleResultScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic>? resultData;

  const BattleResultScreen({super.key, this.resultData});

  @override
  ConsumerState<BattleResultScreen> createState() => _BattleResultScreenState();
}

class _BattleResultScreenState extends ConsumerState<BattleResultScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final outcome = (widget.resultData?['outcome'] as String? ?? '').toLowerCase();
      final sound = ref.read(soundServiceProvider);
      sound.stopBgm();
      if (outcome == 'win' || outcome == 'victory') {
        sound.playVictory();
      } else if (outcome == 'loss' || outcome == 'defeat') {
        sound.playDefeat();
      }
    });
  }

  // Tabletop has no winner, only an estimated win rate (winRate); the server
  // still sends the outcome "draw" for older app builds.
  Color _outcomeColor(String outcome, int? winRate) {
    if (winRate != null) return AppColors.goldAccent;
    switch (outcome.toLowerCase()) {
      case 'win':
      case 'victory':
        return AppColors.victoryGreen;
      case 'loss':
      case 'defeat':
        return AppColors.warRedBright;
      case 'survival':
        return AppColors.goldAccent;
      default:
        return AppColors.drawGray;
    }
  }

  String _outcomeLabel(String outcome, AppLocalizations l10n, int? survivalDays, int? winRate) {
    if (winRate != null) return l10n.battleWinRate(winRate);
    switch (outcome.toLowerCase()) {
      case 'win':
      case 'victory':
        return l10n.battleVictoryFull;
      case 'loss':
      case 'defeat':
        return l10n.battleDefeatFull;
      case 'survival':
        return l10n.battleSurvivedDays(survivalDays ?? 0);
      default:
        return l10n.battleDrawFull;
    }
  }

  IconData _outcomeIcon(String outcome, int? winRate) {
    // The Tabletop mode's own icon (game mode screen).
    if (winRate != null) return Icons.grid_on_outlined;
    switch (outcome.toLowerCase()) {
      case 'win':
      case 'victory':
        return Icons.emoji_events;
      case 'loss':
      case 'defeat':
        return Icons.flag_outlined;
      case 'survival':
        return Icons.hourglass_bottom;
      default:
        return Icons.balance;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final outcome = widget.resultData?['outcome'] as String? ?? '';
    final reportText = widget.resultData?['reportText'] as String? ?? l10n.battleNoReport;
    final shortSummary = widget.resultData?['shortSummary'] as String? ?? '';
    final survivalDays = (widget.resultData?['survivalDays'] as num?)?.toInt();
    final winRate = (widget.resultData?['winRate'] as num?)?.toInt();
    final aiText = (widget.resultData?['reportText'] as String? ?? '').trim();
    // Tabletop's summary and report are only its win-rate line, already the
    // label: the mode's description is shown instead, and no report.
    final subtitle = winRate != null ? l10n.gameModeTabletopDesc : shortSummary;

    final outcomeColor = _outcomeColor(outcome, winRate);

    return Scaffold(
      backgroundColor: AppColors.darkBackground,
      appBar: AppBar(
        title: OneLine.pageTitle(l10n.battleResultTitle),
        leading: IconButton(
          icon: const Icon(Icons.home),
          onPressed: () => context.go(RouteNames.home),
        ),
        actions: [
          // Report the AI output (Google Play's AI-Generated Content policy).
          if (aiText.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.report_outlined),
              tooltip: l10n.aiReportButton,
              onPressed: () => showAiReportSheet(
                context,
                targets: [
                  AiReportTarget(
                    kind: 'battle',
                    text: shortSummary.trim().isEmpty ? aiText : '${shortSummary.trim()}\n\n$aiText',
                  ),
                ],
                strategy: widget.resultData?['strategy'] as String? ?? '',
                gameMode: widget.resultData?['gameMode'] as String? ?? '',
                scenarioId: widget.resultData?['scenarioId'] as String? ?? '',
                worldviewKey: widget.resultData?['worldviewKey'] as String? ?? '',
              ),
            ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(vertical: 24),
              decoration: BoxDecoration(
                color: outcomeColor.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: outcomeColor, width: 2),
              ),
              child: Column(
                children: [
                  Icon(
                    _outcomeIcon(outcome, winRate),
                    color: outcomeColor,
                    size: 56,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _outcomeLabel(outcome, l10n, survivalDays, winRate),
                    style: AppTextStyles.displaySmall.copyWith(
                      color: outcomeColor,
                      letterSpacing: outcome == 'survival' || winRate != null ? 1 : 4,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  if (subtitle.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        subtitle,
                        style: AppTextStyles.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),

            if (winRate == null) ...[
              Text(l10n.battleReport, style: AppTextStyles.headlineSmall),
              const SizedBox(height: 8),
              BattleReportDisplay(reportText: reportText),
              const SizedBox(height: 24),
            ],

            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () {
                      ErrorSnackbar.showSuccess(context, AppLocalizations.of(context)!.battleSavedToHistory);
                    },
                    icon: const Icon(Icons.save_outlined, size: 18),
                    label: Text(l10n.save),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => context.go(RouteNames.battleType),
                    // Room for 「もう一度プレイ」 in one line. On the smallest
                    // phones it gets a little smaller as well.
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
                    ),
                    icon: const Icon(Icons.replay, size: 18),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(l10n.battlePlayAgain),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => context.push(RouteNames.warHistory),
              icon: const Icon(Icons.history_edu_outlined, size: 18),
              label: Text(l10n.battleViewWarHistory),
            ),
            const SizedBox(height: 32),
          ],
        ),
      ),
    );
  }
}
