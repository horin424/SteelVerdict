import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../core/utils/error_messages.dart';
import '../../models/battle_record_model.dart';
import '../../services/battle_api/battle_api_service.dart';
import '../../services/battle_api/cloud_functions_battle_service.dart';
import '../../services/server_call.dart';
import '../auth/auth_providers.dart';
import '../splash/splash_providers.dart';
import '../home/home_providers.dart';
import '../game_mode_selection/game_mode_providers.dart';
import '../settings/settings_providers.dart';
import '../war_history/war_history_providers.dart';
import '../../services/game_config/game_config_providers.dart';


// Battle API service provider
final battleApiServiceProvider = Provider<BattleApiService>((ref) {
  return CloudFunctionsBattleService();
});

// Practice play count provider
final practicePlayCountProvider = StateProvider<int>((ref) => 0);

// Battle result provider (holds the last result)
final battleResultProvider = StateProvider<BattleResponse?>((ref) => null);

// Battle controller state
class BattleControllerState {
  final bool isSubmitting;
  final String? errorMessage;
  final BattleResponse? result;
  final int strategyCharCount;
  final bool showAdChoice; // true when practice ad is due — show watch/skip choice

  const BattleControllerState({
    this.isSubmitting = false,
    this.errorMessage,
    this.result,
    this.strategyCharCount = 0,
    this.showAdChoice = false,
  });

  BattleControllerState copyWith({
    bool? isSubmitting,
    String? errorMessage,
    BattleResponse? result,
    int? strategyCharCount,
    bool? showAdChoice,
  }) {
    return BattleControllerState(
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: errorMessage,
      result: result ?? this.result,
      strategyCharCount: strategyCharCount ?? this.strategyCharCount,
      showAdChoice: showAdChoice ?? this.showAdChoice,
    );
  }
}

class BattleController extends StateNotifier<BattleControllerState> {
  final Ref _ref;

  BattleController(this._ref) : super(const BattleControllerState());

  void updateCharCount(int count) {
    state = state.copyWith(strategyCharCount: count);
  }

  // Called by the UI when user picks "Watch Ad" during practice ad prompt
  Future<void> watchPracticeAd() async {
    // Busy already: the page shows that something is coming, and the strategy
    // can't be sent a second time meanwhile.
    state = state.copyWith(showAdChoice: false, isSubmitting: true);
    await _showAd(stillWanted: () => mounted);
  }

  // Called by the UI when user picks "Skip (-1 ticket)" during practice ad
  // prompt. False without a ticket: then the next try brings the choice again.
  Future<bool> skipPracticeAd() async {
    state = state.copyWith(showAdChoice: false, isSubmitting: true);
    try {
      await callServer('skipAd');
      _ref.invalidate(currentUserModelProvider);
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'failed-precondition') {
        _ref.read(practicePlayCountProvider.notifier).state--;
        if (mounted) state = state.copyWith(isSubmitting: false);
        return false;
      }
    } catch (_) {}
    return true;
  }

  // Called by tabletop overlay "Watch Ad" button
  Future<void> watchTabletopAd() =>
      // The battle may be over before the ad is there: not over its result.
      _showAd(stillWanted: () => mounted && state.isSubmitting);

  Future<void> _showAd({required bool Function() stillWanted}) async {
    try {
      await _ref
          .read(adServiceProvider)
          .showInterstitialAd(stillWanted: stillWanted);
    } catch (_) {}
  }

  /// Nothing about an ad may stop the battle.
  void _askForAd() {
    try {
      _ref.read(adServiceProvider).loadInterstitialAd();
    } catch (_) {}
  }

  // Called by tabletop overlay skip button
  Future<bool> skipTabletopAd() async {
    try {
      await callServer('skipAd');
      _ref.invalidate(currentUserModelProvider);
      return true;
    } on FirebaseFunctionsException catch (e) {
      if (e.code == 'failed-precondition') {
        state = state.copyWith(errorMessage: 'err_skip_no_tickets');
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  Future<BattleResponse?> submitBattle({
    required String scenarioId,
    required String gameMode,
    required String strategy,
  }) async {
    state = state.copyWith(isSubmitting: true, errorMessage: null, showAdChoice: false);

    try {
      final race = _ref.read(currentRaceProvider);
      if (race == null) {
        state = state.copyWith(
          isSubmitting: false,
          errorMessage: 'err_no_race_found',
        );
        return null;
      }

      // Check the ticket cost of this battle (accounts for model choice)
      final cost = battleTicketCost(
        gameMode,
        _ref.read(selectedModelProvider),
        _ref.read(ticketCostsProvider),
      );

      if (cost > 0) {
        final userModel = await _ref.read(currentUserModelProvider.future);
        final modes = await _ref.read(modeAvailabilityProvider.future);
        // The server looks at the plan before the tickets. Leave a mode the
        // plan doesn't open to it: "not enough tickets" here would send the
        // player to buy tickets that don't open the mode either.
        final needsPlan = (gameMode == 'epic' && !modes.epicAvailable) ||
            (gameMode == 'boss' && !modes.bossAvailable);
        if (userModel != null && !needsPlan && userModel.ticketCount < cost) {
          state = state.copyWith(
            isSubmitting: false,
            errorMessage: 'err_not_enough_tickets:$cost',
          );
          return null;
        }
      }

      // For practice mode: show ad choice every 3rd play
      if (gameMode == 'practice') {
        final playCount = _ref.read(practicePlayCountProvider);
        final newCount = playCount + 1;
        _ref.read(practicePlayCountProvider.notifier).state = newCount;
        if (newCount % 3 == 0) {
          // Signal UI to show Watch Ad / Skip choice
          state = state.copyWith(isSubmitting: false, showAdChoice: true);
          return null; // Battle will resume after user makes a choice
        }
        // The prompt says that an ad is ready, so it is asked for one play ahead.
        if (newCount % 3 == 2) _askForAd();
      } else if (gameMode == 'tabletop') {
        _askForAd(); // The overlay offers it.
      }

      final selectedModel = _ref.read(selectedModelProvider);
      final selectedWorldview = _ref.read(selectedWorldviewKeyProvider);
      final locale = _ref.read(localeProvider).languageCode;
      final request = BattleRequest(
        playerStrategy: strategy,
        raceStats: race.stats,
        scenarioId: scenarioId,
        gameMode: gameMode,
        modelChoice: selectedModel,
        raceName: race.raceName,
        worldviewKey: selectedWorldview,
        locale: locale,
      );

      final battleApiService = _ref.read(battleApiServiceProvider);
      final response = await battleApiService.submitBattle(request);

      // Save to local storage if not practice
      if (gameMode != 'practice') {
        await _saveBattleRecord(
          scenarioId: scenarioId,
          gameMode: gameMode,
          strategy: strategy,
          response: response,
          raceStats: race.stats,
          worldviewKey: selectedWorldview,
        );
      }

      // Update personal best for history_puzzle
      if (gameMode == 'history_puzzle') {
        _updatePersonalBest(scenarioId, response.outcome);
      }

      // Log analytics
      final analytics = _ref.read(analyticsServiceProvider);
      await analytics.logBattleCompleted(
        mode: gameMode,
        scenarioId: scenarioId,
        outcome: response.outcome,
      );

      // Refresh ticket count (Cloud Function deducted server-side)
      _ref.invalidate(currentUserModelProvider);

      state = state.copyWith(isSubmitting: false, result: response);
      _ref.read(battleResultProvider.notifier).state = response;
      return response;
    } on FirebaseFunctionsException catch (e) {
      if (!mounted) return null; // The page was left: nobody to tell.
      final msg = e.message ?? '';
      final refusal = aiLimitError(msg) ?? ticketError(msg);
      final String errorMessage;
      if (refusal != null) {
        // A daily AI limit was reached (functions/src/limits), or the account
        // has fewer tickets than the app thought.
        errorMessage = refusal;
      } else if (msg.contains('CONTENT_FILTER_BLOCKED')) {
        errorMessage = 'content_filter_blocked';
      } else if (msg.contains('OUTCOME_PARSE_FAILED') ||
          msg.contains('empty report')) {
        errorMessage = 'battle_failed_retry';
      } else if (msg.contains('Authentication')) {
        errorMessage = 'battle_sign_in_required';
      } else if (msg.contains('MODE_LOCKED')) {
        // The server refused Epic or Boss: the perk has ended since the mode
        // screen was drawn. Show the same text as the lock on that screen.
        errorMessage = gameMode == 'boss' ? 'mode_locked_boss' : 'mode_locked_epic';
      } else {
        errorMessage = 'battle_failed_retry';
      }
      state = state.copyWith(isSubmitting: false, errorMessage: errorMessage);
      return null;
    } catch (e) {
      if (!mounted) return null;
      state = state.copyWith(isSubmitting: false, errorMessage: 'battle_failed_retry');
      return null;
    }
  }

  void _updatePersonalBest(String scenarioId, String outcome) {
    try {
      final storage = _ref.read(hiveStorageServiceProvider);
      final key = 'pb_$scenarioId';
      final raw = storage.getSetting(key, defaultValue: null);
      int wins = 0, total = 0;
      if (raw != null) {
        final map = jsonDecode(raw as String) as Map<String, dynamic>;
        wins = (map['wins'] as int?) ?? 0;
        total = (map['total'] as int?) ?? 0;
      }
      total += 1;
      if (outcome == 'win') wins += 1;
      storage.saveSetting(key, jsonEncode({'wins': wins, 'total': total}));
    } catch (_) {}
  }

  Future<void> _saveBattleRecord({
    required String scenarioId,
    required String gameMode,
    required String strategy,
    required BattleResponse response,
    required Map<String, int> raceStats,
    required String worldviewKey,
  }) async {
    try {
      final record = BattleRecordModel(
        id: const Uuid().v4(),
        scenarioId: scenarioId,
        gameMode: gameMode,
        playerStrategy: strategy,
        aiReport: response.reportText,
        playerStats: raceStats,
        outcome: response.outcome,
        createdAt: DateTime.now(),
        isFavorite: false,
        scenarioTitle:
            _ref.read(gameConfigProvider).scenarios[scenarioId]?.title ??
                scenarioId,
        worldviewKey: worldviewKey.isNotEmpty
            ? worldviewKey
            : (response.worldviewKey ?? ''),
        survivalDays: response.survivalDays,
        winRate: response.winRate,
      );

      final storageService = _ref.read(hiveStorageServiceProvider);
      await storageService.saveBattleRecord(record);
      // The 戦史 list keeps what it read earlier in the app session, so a new
      // battle appeared there only after pulling down to refresh. Have it read
      // the phone's records again.
      _ref.invalidate(battleRecordsProvider);
    } catch (e) {
      // Non-fatal - battle still completed
    }
  }
}

final battleControllerProvider =
    StateNotifierProvider.autoDispose<BattleController, BattleControllerState>((ref) {
  return BattleController(ref);
});
