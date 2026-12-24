// The battle screen when a strategy is sent: with too few tickets it says how
// many the battle needs, without the plan for a boss battle it names that plan,
// and while a tabletop battle is being judged its waiting screen shows plain
// texts.
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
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

/// Counts the battles it gets. Refuses them with [refusal], or never answers.
class SlowJudge implements BattleApiService {
  SlowJudge([this.refusal]);
  final String? refusal;
  int battles = 0;

  @override
  Future<BattleResponse> submitBattle(BattleRequest request) async {
    battles++;
    if (refusal != null) {
      // ignore: invalid_use_of_protected_member
      throw FirebaseFunctionsException(code: 'aborted', message: refusal!);
    }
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
/// tickets, the player has [tickets] and the plan [tier]. The server refuses
/// the battle with [refusal], if given. A test can bring its own [judge], and
/// [more] stand-ins.
Future<SlowJudge> sendStrategy(
  WidgetTester tester,
  String lang,
  String mode, {
  int cost = 0,
  int tickets = 0,
  SubscriptionTier tier = SubscriptionTier.sub3000,
  ModelChoice model = ModelChoice.gemini,
  String? refusal,
  int practiceBattlesBefore = 0,
  SlowJudge? judge,
  List<Override> more = const [],
}) async {
  judge ??= SlowJudge(refusal);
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
          (ref) async => UserModel.empty('u').copyWith(
            ticketCount: tickets,
            subscriptionTier: tier,
            isBossEnabled: tier == SubscriptionTier.sub3000,
          ),
        ),
        ticketCostsProvider.overrideWithValue({
          'practice': 0,
          'normal': 1,
          mode: cost,
        }),
        selectedModelProvider.overrideWith((ref) => model),
        practicePlayCountProvider.overrideWith((ref) => practiceBattlesBefore),
        battleApiServiceProvider.overrideWithValue(judge),
        ...more,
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

  // A boss battle is not chosen on the mode page: the price of the mode chosen
  // there last (Normal, 1 ticket) let it go to the server, which refused it.
  for (final (lang, message) in const [
    ('ja', 'チケットが足りません。5枚必要です。'),
    ('en', 'Not enough tickets. You need 5.'),
  ]) {
    testWidgets('a boss battle has its own price ($lang)', (tester) async {
      final judge = await sendStrategy(
        tester,
        lang,
        'boss',
        cost: 5,
        tickets: 3,
      );
      expect(find.text(message), findsOneWidget);
      expect(judge.battles, 0);
      await closeBattle(tester);
    });
  }

  testWidgets('a boss battle judged by Claude costs 3', (tester) async {
    final judge = await sendStrategy(
      tester,
      'ja',
      'boss',
      cost: 5,
      tickets: 3,
      model: ModelChoice.claude,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(judge.battles, 1);
    await closeBattle(tester);
  });

  // The server looks at the plan before the tickets. So must the app, or the
  // player buys tickets first and hears about the plan afterwards.
  for (final (lang, mode, message) in const [
    ('ja', 'boss', '覇王サブスクリプションが必要'),
    ('en', 'boss', 'Requires Warlord subscription'),
    ('ja', 'epic', '司令官サブスクリプション以上が必要'),
  ]) {
    testWidgets('no plan for it and too few tickets: names the plan '
        '($mode, $lang)', (tester) async {
      final judge = await sendStrategy(
        tester,
        lang,
        mode,
        cost: 5,
        tickets: 3,
        tier: SubscriptionTier.free,
        refusal: 'MODE_LOCKED',
      );
      expect(find.text(message), findsOneWidget);
      expect(judge.battles, 1);
      await closeBattle(tester);
    });
  }

  for (final (lang, message) in const [
    ('ja', 'チケットが足りません。5枚必要です。'),
    ('en', 'Not enough tickets. You need 5.'),
  ]) {
    testWidgets('fewer tickets on the server than in the app: the same '
        'message, not the server\'s words ($lang)', (tester) async {
      final judge = await sendStrategy(
        tester,
        lang,
        'boss',
        cost: 5,
        tickets: 9,
        refusal: 'Not enough tickets. Need 5, have 3.',
      );
      expect(judge.battles, 1);
      expect(find.text(message), findsOneWidget);
      await closeBattle(tester);
    });
  }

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
