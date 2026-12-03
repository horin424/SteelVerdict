import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:strategy_game/bootstrap/hive_adapters.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/battle/screens/battle_result_screen.dart';
import 'package:strategy_game/features/war_history/widgets/history_list_tile.dart';
import 'package:strategy_game/models/battle_record_model.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/services/battle_api/battle_api_service.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/sound/sound_service.dart';
import 'package:strategy_game/services/sound/sound_service_provider.dart';

/// テーブルトップ shows its estimated win rate, not 引き分け (3 Dec 2026).
///
/// Tabletop only estimates a win rate, so it always ended in 引き分け. The
/// server now sends winRate (0–100) next to the outcome "draw" (kept for older
/// app builds); the app shows 「推定勝率 70%」 on the result, in the history
/// and on the 戦記, and the mode's description says what it does.
void main() {
  BattleRecordModel record({int? winRate, String gameMode = 'tabletop'}) => BattleRecordModel(
        id: 'r1',
        scenarioId: 's1',
        gameMode: gameMode,
        playerStrategy: '高地に弓兵を置く',
        aiReport: '推定勝率：70%',
        playerStats: const {'strength': 5},
        outcome: 'draw',
        createdAt: DateTime(2026, 12, 3, 14),
        isFavorite: false,
        scenarioTitle: '初出撃',
        worldviewKey: 'aces_high',
        winRate: winRate,
      );

  group('the data', () {
    test('the server response carries winRate; other modes have none', () {
      final tabletop = BattleResponse.fromJson({
        'reportText': '推定勝率：70%', 'outcome': 'draw', 'shortSummary': '推定勝率：70%',
        'ticketsConsumed': 0, 'winRate': 70,
      });
      expect(tabletop.winRate, 70);
      expect(tabletop.outcome, 'draw');
      final normal = BattleResponse.fromJson({
        'reportText': 'The ridge held.', 'outcome': 'win', 'shortSummary': 'The ridge held', 'ticketsConsumed': 1,
      });
      expect(normal.winRate, isNull);
    });

    test('a record keeps winRate through JSON; without one there is no key', () {
      expect(BattleRecordModel.fromJson(record(winRate: 70).toJson()).winRate, 70);
      expect(record().toJson().containsKey('winRate'), isFalse);
      expect(BattleRecordModel.fromJson(record().toJson()).winRate, isNull);
      expect(record().copyWith(winRate: 40).winRate, 40);
    });

    test('a record keeps winRate in the phone storage (Hive field 12)', () async {
      final dir = await Directory.systemTemp.createTemp('tabletop_hive');
      Hive.init(dir.path);
      registerHiveAdapters();
      var box = await Hive.openBox<BattleRecordModel>('records_test');
      await box.put('with', record(winRate: 70));
      await box.put('without', record());
      await box.close();
      box = await Hive.openBox<BattleRecordModel>('records_test');
      expect(box.get('with')!.winRate, 70);
      expect(box.get('with')!.outcome, 'draw');
      expect(box.get('without')!.winRate, isNull);
      expect(box.get('without')!.survivalDays, isNull);
      await Hive.deleteFromDisk();
      await dir.delete(recursive: true);
    });
  });

  Widget app(Widget home, {String lang = 'ja'}) => ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(_SilentSound()),
          gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
        ],
        child: MaterialApp(
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      );

  group('the result screen', () {
    final tabletop = <String, dynamic>{
      'reportText': '推定勝率：70%', 'outcome': 'draw', 'shortSummary': '推定勝率：70%',
      'gameMode': 'tabletop', 'scenarioId': 's1', 'winRate': 70,
    };

    testWidgets('tabletop: 「推定勝率 70%」 and what the mode does, no 引き分け, no repeated report', (tester) async {
      await tester.pumpWidget(app(BattleResultScreen(resultData: tabletop)));
      await tester.pump();
      expect(find.text('推定勝率 70%'), findsOneWidget);
      expect(find.text('10回の模擬戦からAIが勝率を予測。'), findsOneWidget);
      expect(find.text('引き分け'), findsNothing);
      expect(find.text('推定勝率：70%'), findsNothing, reason: 'the line is the label already');
      expect(find.text('戦闘レポート'), findsNothing);
    });

    testWidgets('tabletop in English: "Win rate 70%"', (tester) async {
      await tester.pumpWidget(app(BattleResultScreen(resultData: tabletop), lang: 'en'));
      await tester.pump();
      expect(find.text('Win rate 70%'), findsOneWidget);
      expect(find.text('The AI estimates your win rate from 10 simulated battles.'), findsOneWidget);
      expect(find.text('DRAW'), findsNothing);
    });

    testWidgets('a battle that is a draw (no winRate) still shows 引き分け and its report', (tester) async {
      await tester.pumpWidget(app(const BattleResultScreen(resultData: {
        'reportText': '両軍とも退いた。', 'outcome': 'draw', 'shortSummary': '両軍とも退いた', 'gameMode': 'normal',
      })));
      await tester.pump();
      expect(find.text('引き分け'), findsOneWidget);
      expect(find.text('戦闘レポート'), findsOneWidget);
      expect(find.textContaining('推定勝率'), findsNothing);
    });
  });

  group('the history list', () {
    Widget tile(BattleRecordModel r) => app(Scaffold(
          body: HistoryListTile(record: r, onTap: () {}, onToggleFavorite: () {}),
        ));

    testWidgets('a tabletop record: 「推定勝率 70%」', (tester) async {
      await tester.pumpWidget(tile(record(winRate: 70)));
      expect(find.text('推定勝率 70%'), findsOneWidget);
      expect(find.text('引き分け'), findsNothing);
    });

    testWidgets('a tabletop record from before winRate: 引き分け as before', (tester) async {
      await tester.pumpWidget(tile(record()));
      expect(find.text('引き分け'), findsOneWidget);
    });
  });
}

/// No audio in tests: every call is a finished Future.
class _SilentSound implements SoundService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
