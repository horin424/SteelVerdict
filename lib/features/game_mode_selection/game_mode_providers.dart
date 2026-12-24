import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../services/battle_api/battle_api_service.dart';
import '../../models/worldview_model.dart';
import '../../services/game_config/game_config_providers.dart';
import '../auth/auth_providers.dart';
import '../world_setting/visible_worlds.dart';
import '../world_setting/world_setting_providers.dart';

// selectedWorldviewKeyProvider moved to world_setting_providers.dart so that
// auth_providers.dart can use it without an import cycle. Re-exported here so
// the many existing `import 'game_mode_providers.dart'` sites keep working.
export '../world_setting/world_setting_providers.dart'
    show selectedWorldviewKeyProvider;

// Selected game mode
final selectedGameModeProvider = StateProvider<String>((ref) => 'normal');

// Selected AI model
final selectedModelProvider = StateProvider<ModelChoice>(
  (ref) => ModelChoice.gemini,
);

// The worldviews players can pick: those with at least one scenario
// (visible_worlds.dart). Admin screens read gameConfigProvider for all of them.
final availableWorldviewsProvider = Provider<Map<String, WorldviewModel>>((
  ref,
) {
  final config = ref.watch(gameConfigProvider);
  return playableWorldviews(config);
});

/// The world to move the selection to when the selected one is not shown, or
/// null. Stays null until the real config has arrived: the loading fallback
/// holds a single world and would move every player to it.
final worldviewFallbackKeyProvider = Provider<String?>((ref) {
  if (!ref.watch(gameConfigLoadedProvider)) return null;
  return worldviewFallbackKey(
    ref.watch(availableWorldviewsProvider),
    ref.watch(selectedWorldviewKeyProvider),
  );
});

// Mode availability (based on subscription)
class ModeAvailability {
  final bool normalAvailable;
  final bool tabletopAvailable;
  final bool epicAvailable;
  final bool bossAvailable;
  final bool practiceAvailable;
  final bool historyPuzzleAvailable;

  const ModeAvailability({
    this.normalAvailable = true,
    this.tabletopAvailable = true,
    this.epicAvailable = false,
    this.bossAvailable = false,
    this.practiceAvailable = true,
    this.historyPuzzleAvailable = true,
  });
}

final modeAvailabilityProvider = FutureProvider<ModeAvailability>((ref) async {
  final userModel = await ref.watch(currentUserModelProvider.future);
  if (userModel == null) return const ModeAvailability();

  final isEpicEnabled = userModel.subscriptionTier.name != 'free';
  final isBossEnabled = userModel.isBossEnabled;

  return ModeAvailability(
    normalAvailable: true,
    tabletopAvailable: true,
    epicAvailable: isEpicEnabled,
    bossAvailable: isBossEnabled,
    practiceAvailable: true,
    historyPuzzleAvailable: true,
  );
});

// Ticket costs from Firestore game config
final ticketCostsProvider = Provider<Map<String, int>>((ref) {
  final config = ref.watch(gameConfigProvider);
  return config.ticketCosts;
});

/// Modes the server always runs on Gemini, whatever model is picked
/// (submitBattle.ts), so the model picker is locked for them.
const geminiOnlyModes = {'practice', 'tabletop'};

/// Modes the server charges the Practice price for (free today).
const practicePricedModes = {'practice', 'tabletop', 'history_puzzle'};

/// What a battle in [mode] costs, considering the model choice. It must match
/// what submitBattle charges: Tabletop with Claude picked showed Claude's 3
/// tickets, though the server runs it free on Gemini (B22).
int battleTicketCost(String mode, ModelChoice model, Map<String, int> costs) {
  if (practicePricedModes.contains(mode)) return costs['practice'] ?? 0;

  // Claude has its own cost
  if (model == ModelChoice.claude) {
    return costs['claude'] ?? 3;
  }

  // Otherwise use mode-based cost
  return costs[mode] ?? 1;
}

/// The cost of the mode chosen on the mode page. A boss battle is not chosen
/// there, so the battle itself asks [battleTicketCost].
final effectiveTicketCostProvider = Provider<int>((ref) {
  return battleTicketCost(
    ref.watch(selectedGameModeProvider),
    ref.watch(selectedModelProvider),
    ref.watch(ticketCostsProvider),
  );
});
