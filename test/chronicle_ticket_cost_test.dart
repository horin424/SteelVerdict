// ⑩ (the client agreed, 4 Dec 2026): on the top plan (覇王, sub3000) a 戦記 is
// free, as the server (generateWarHistory) charges it, but the 「戦記を生成」
// button showed 3 tickets. It now shows what the player pays: 0 on the top
// plan, the Epic price (3) on the others, as before.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/widgets/primary_button.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/war_history/screens/war_history_detail_screen.dart';
import 'package:strategy_game/features/war_history/war_history_providers.dart';
import 'package:strategy_game/models/battle_record_model.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/models/war_history_model.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';

UserModel _user(String tier) => UserModel.fromJson({'uid': 'u1', 'subscriptionTier': tier});

void main() {
  group('the price for the button', () {
    ProviderContainer container(UserModel? Function() user) {
      final c = ProviderContainer(overrides: [
        gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
        currentUserModelProvider.overrideWith((ref) async => user()),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('the top plan (覇王): 0, as the server charges', () async {
      final c = container(() => _user('sub3000'));
      await c.read(currentUserModelProvider.future);
      expect(c.read(chronicleTicketCostProvider), 0);
    });

    test('the other plans: 3, as before', () async {
      for (final tier in ['free', 'sub500', 'sub1000']) {
        final c = container(() => _user(tier));
        await c.read(currentUserModelProvider.future);
        expect(c.read(chronicleTicketCostProvider), 3, reason: tier);
      }
    });

    test('the account not read yet, or signed out: 3, as before', () async {
      final loading = container(() => _user('sub3000'));
      expect(loading.read(chronicleTicketCostProvider), 3);

      final signedOut = container(() => null);
      await signedOut.read(currentUserModelProvider.future);
      expect(signedOut.read(chronicleTicketCostProvider), 3);
    });

    test('a new plan shows once the account is read again', () async {
      var tier = 'sub1000';
      final c = container(() => _user(tier));
      await c.read(currentUserModelProvider.future);
      expect(c.read(chronicleTicketCostProvider), 3);

      tier = 'sub3000';
      c.invalidate(currentUserModelProvider);
      await c.read(currentUserModelProvider.future);
      expect(c.read(chronicleTicketCostProvider), 0);
    });
  });

  group('the 戦史 detail screen', () {
    final record = BattleRecordModel(
      id: 'r1',
      scenarioId: 'scenario_001',
      gameMode: 'normal',
      playerStrategy: '高地に弓兵を置く',
      aiReport: '夜明けまで尾根を守り抜いた。',
      playerStats: const {'strength': 5},
      outcome: 'win',
      createdAt: DateTime(2026, 12, 4, 9),
      isFavorite: false,
      scenarioTitle: '初出撃',
      worldviewKey: '1830_fantasy',
    );

    Future<void> pumpDetail(WidgetTester tester, String tier) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
          currentUserModelProvider.overrideWith((ref) async => _user(tier)),
          battleRecordsProvider.overrideWith((ref) async => [record]),
          warHistoriesProvider.overrideWith((ref) async => <WarHistoryModel>[]),
        ],
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WarHistoryDetailScreen(recordId: 'r1'),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Finder onButton(String text) =>
        find.descendant(of: find.byType(PrimaryButton), matching: find.text(text));

    testWidgets('the top plan (覇王): 「戦記を生成」 shows 0 tickets', (tester) async {
      await pumpDetail(tester, 'sub3000');
      expect(onButton('戦記を生成'), findsOneWidget);
      expect(onButton('0'), findsOneWidget);
      expect(onButton('3'), findsNothing);
    });

    testWidgets('another plan: 3 tickets, as before', (tester) async {
      await pumpDetail(tester, 'sub1000');
      expect(onButton('戦記を生成'), findsOneWidget);
      expect(onButton('3'), findsOneWidget);
    });
  });
}
