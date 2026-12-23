// The battle screen when a strategy is sent: with too few tickets it says how
// many the battle needs, and while a tabletop battle is being judged its
// waiting screen shows plain texts.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/app.dart' show appScaffoldMessengerKey;
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/features/ai_notice/ai_notice_dialog.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/battle/battle_providers.dart';
import 'package:strategy_game/features/battle/screens/battle_screen.dart';
import 'package:strategy_game/features/battle/widgets/general_staff_overlay.dart';
import 'package:strategy_game/features/game_mode_selection/game_mode_providers.dart';
import 'package:strategy_game/features/scenario_selection/scenario_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/race_model.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/services/battle_api/battle_api_service.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';
import 'package:strategy_game/services/sound/sound_service.dart';
import 'package:strategy_game/services/sound/sound_service_provider.dart';

/// A phone whose player has agreed to the AI notice.
class _Settings extends HiveStorageService {
  @override
  dynamic getSetting(String key, {dynamic defaultValue}) =>
      key == aiNoticeSettingKey ? aiNoticeVersion : defaultValue;
}

class _Silence implements SoundService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// Counts the battles it gets and never answers.
class SlowJudge implements BattleApiService {
  int battles = 0;

  @override
  Future<BattleResponse> submitBattle(BattleRequest request) {
    battles++;
    return Completer<BattleResponse>().future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

Future<void> settle(WidgetTester tester) async {
  // Not pumpAndSettle: the screen has an animation without an end.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Opens a battle in [mode] and sends a strategy. The battle costs [cost]
/// tickets, the player has [tickets].
Future<SlowJudge> sendStrategy(
  WidgetTester tester,
  String lang,
  String mode, {
  int cost = 0,
  int tickets = 0,
  int practiceBattlesBefore = 0,
}) async {
  final judge = SlowJudge();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        soundServiceProvider.overrideWithValue(_Silence()),
        hiveStorageServiceProvider.overrideWithValue(_Settings()),
        currentRaceProvider.overrideWithValue(
          RaceModel(
            id: 'r1',
            raceName: '鉄の軍団',
            worldviewKey: '1830_fantasy',
            stats: const {'strength': 5},
            createdAt: DateTime(2026, 12, 23),
          ),
        ),
        scenariosProvider.overrideWithValue(const []),
        gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
        currentUserModelProvider.overrideWith(
          (ref) async => UserModel.empty('u').copyWith(ticketCount: tickets),
        ),
        effectiveTicketCostProvider.overrideWithValue(cost),
        practicePlayCountProvider.overrideWith((ref) => practiceBattlesBefore),
        battleApiServiceProvider.overrideWithValue(judge),
      ],
      child: MaterialApp(
        scaffoldMessengerKey: appScaffoldMessengerKey,
        theme: AppTheme.darkTheme,
        locale: Locale(lang),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BattleScreen(scenarioId: 's1', gameMode: mode),
      ),
    ),
  );
  await settle(tester);
  await tester.enterText(find.byType(TextField).first, 'Hold the ridge.');
  final send = find.byType(ElevatedButton);
  await tester.ensureVisible(send);
  await tester.tap(send);
  await settle(tester);
  return judge;
}

/// Closes the screen and lets the wait before its next text run out.
Future<void> closeBattle(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
}

void main() {
  for (final (lang, message) in const [
    ('ja', 'チケットが足りません。3枚必要です。'),
    ('en', 'Not enough tickets. You need 3.'),
  ]) {
    testWidgets('too few tickets: how many it needs ($lang)', (tester) async {
      final judge = await sendStrategy(
        tester,
        lang,
        'epic',
        cost: 3,
        tickets: 2,
      );
      expect(find.text(message), findsOneWidget);
      expect(judge.battles, 0);
      await closeBattle(tester);
    });
  }

  testWidgets('just enough tickets: the battle goes out', (tester) async {
    final judge = await sendStrategy(tester, 'ja', 'epic', cost: 3, tickets: 3);
    expect(find.byType(SnackBar), findsNothing);
    expect(judge.battles, 1);
    await closeBattle(tester);
  });

  testWidgets('waiting for a tabletop battle: plain texts', (tester) async {
    final judge = await sendStrategy(tester, 'ja', 'tabletop');
    expect(judge.battles, 1);
    expect(find.text('参謀本部'), findsOneWidget);
    final texts = tester.renderObjectList<RenderParagraph>(
      find.descendant(
        of: find.byType(GeneralStaffOverlay),
        matching: find.byType(RichText),
      ),
    );
    for (final text in texts) {
      // Flutter draws two yellow lines under text that is on no page.
      expect(
        text.text.style?.decoration,
        isNot(TextDecoration.underline),
        reason: text.text.toPlainText(),
      );
    }
    await closeBattle(tester);
  });
}
