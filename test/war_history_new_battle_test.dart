// A new battle shows in the 戦史 list without pulling down to refresh. The list
// (battleRecordsProvider) keeps what it read earlier in the app session, and
// saving a battle used to leave it as it was: a battle played after the list
// had been opened once was missing until a pull-down.
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/battle/battle_providers.dart';
import 'package:strategy_game/features/game_mode_selection/game_mode_providers.dart';
import 'package:strategy_game/features/home/home_providers.dart';
import 'package:strategy_game/features/settings/settings_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/features/war_history/war_history_providers.dart';
import 'package:strategy_game/features/world_setting/world_setting_providers.dart';
import 'package:strategy_game/models/battle_record_model.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/race_model.dart';
import 'package:strategy_game/services/analytics/analytics_service.dart';
import 'package:strategy_game/services/battle_api/battle_api_service.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';

/// The phone's battle records, in memory.
class _Storage extends HiveStorageService {
  final records = <BattleRecordModel>[];

  @override
  Future<void> saveBattleRecord(BattleRecordModel record) async => records.add(record);

  @override
  List<BattleRecordModel> getBattleRecords() => List.of(records);

  @override
  dynamic getSetting(String key, {dynamic defaultValue}) => defaultValue;
}

/// The server: every battle is a win.
class _Api implements BattleApiService {
  @override
  Future<BattleResponse> submitBattle(BattleRequest request) async => const BattleResponse(
        reportText: 'The ridge held until dawn.',
        outcome: 'win',
        shortSummary: 'Victory',
        ticketsConsumed: 0,
      );
}

/// Analytics that sends nothing.
class _Analytics implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// The chosen world, without Hive.
class _World extends SelectedWorldviewNotifier {
  @override
  String build() => '1830_fantasy';
}

void main() {
  ProviderContainer container(_Storage storage) {
    final c = ProviderContainer(overrides: [
      hiveStorageServiceProvider.overrideWithValue(storage),
      localDataUidProvider.overrideWithValue('uidAlice'),
      battleApiServiceProvider.overrideWithValue(_Api()),
      analyticsServiceProvider.overrideWithValue(_Analytics()),
      gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
      currentRaceProvider.overrideWithValue(RaceModel(
        id: 'r1',
        raceName: '鉄の軍団',
        worldviewKey: '1830_fantasy',
        stats: const {'strength': 5},
        createdAt: DateTime(2026, 12, 4),
      )),
      effectiveTicketCostProvider.overrideWithValue(0),
      selectedWorldviewKeyProvider.overrideWith(_World.new),
      localeProvider.overrideWith((ref) => const Locale('ja')),
    ]);
    addTearDown(c.dispose);
    // The battle controller is autoDispose: keep it alive across the awaits.
    c.listen(battleControllerProvider, (_, _) {});
    return c;
  }

  Future<BattleResponse?> playBattle(ProviderContainer c) =>
      c.read(battleControllerProvider.notifier).submitBattle(
            scenarioId: 'scenario_001',
            gameMode: 'tabletop',
            strategy: 'Hold the ridge and wait for dawn.',
          );

  test('a battle played after the list was opened is in the list', () async {
    final storage = _Storage();
    final c = container(storage);
    // The 戦史 screen was opened earlier in this app session.
    expect(await c.read(battleRecordsProvider.future), isEmpty);

    expect((await playBattle(c))?.outcome, 'win');
    expect(storage.records, hasLength(1));

    final list = await c.read(battleRecordsProvider.future);
    expect(list.map((r) => r.id), [storage.records.single.id]);
  });

  test('the open list shows each new battle by itself', () async {
    final storage = _Storage();
    final c = container(storage);
    List<BattleRecordModel>? shown;
    c.listen<AsyncValue<List<BattleRecordModel>>>(
      battleRecordsProvider,
      (_, next) => shown = next.valueOrNull,
      fireImmediately: true,
    );
    await c.read(battleRecordsProvider.future);
    expect(shown, isEmpty);

    await playBattle(c);
    await pumpEventQueue();
    expect(shown, hasLength(1));

    await playBattle(c);
    await pumpEventQueue();
    expect(shown, hasLength(2));
  });
}
