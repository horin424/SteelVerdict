// The notice before the player's text first goes to an AI company (Apple App
// Review Guideline 5.1.2(i)): asked once per phone; after 「キャンセル」 nothing is
// sent and the notice shows again next time; the Profile tab shows it again
// with 「閉じる」 only.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/widgets/primary_button.dart';
import 'package:strategy_game/features/ai_notice/ai_notice_dialog.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/features/war_history/screens/war_history_detail_screen.dart';
import 'package:strategy_game/features/war_history/war_history_providers.dart';
import 'package:strategy_game/models/battle_record_model.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/models/war_history_model.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';

/// The phone's settings, kept in memory.
class _Settings extends HiveStorageService {
  final Map<String, dynamic> values = {};

  @override
  Future<void> saveSetting(String key, dynamic value) async => values[key] = value;

  @override
  dynamic getSetting(String key, {dynamic defaultValue}) => values[key] ?? defaultValue;
}

/// Counts the chronicles asked for instead of calling the server.
class _Chronicles extends WarHistoryController {
  _Chronicles(super.ref);

  int calls = 0;

  @override
  Future<WarHistoryModel?> generateWarChronicle(BattleRecordModel record) async {
    calls++;
    return null;
  }
}

const _jaLines = [
  'AIへの送信について',
  '戦闘レポートと戦記はAIが作成します。\nそのため次の内容を当社サーバーを経由してAI事業者に送信します。',
  '送信先：Google（Gemini）とAnthropic（Claude）',
  '送信する内容：入力した戦略と種族名・能力値',
  '戦記の作成時：その戦闘の結果と戦闘レポートの一部も送信します',
  '送信しない内容：メールアドレスなどのアカウント情報',
  '戦略には個人情報を書かないでください。\n詳しくはプライバシーポリシーをご覧ください。',
  'プライバシーポリシー',
  'キャンセル',
  '同意して続ける',
];

const _enLines = [
  'About data sent to AI',
  'Battle reports and war chronicles are written by AI.\n'
      'To make them, the following is sent through our server to AI providers.',
  'Sent to: Google (Gemini) and Anthropic (Claude)',
  "What is sent: the strategy you write and your race's name and stats",
  "For a war chronicle: also the battle's result and part of its battle report",
  'Not sent: your email address or other account details',
  "Please don't write personal information in your strategies.\nFor details, see the Privacy Policy.",
  'Privacy Policy',
  'Cancel',
  'Agree and continue',
];

void main() {
  group('the notice before an AI request', () {
    late _Settings settings;
    late List<bool> answers;

    setUp(() {
      settings = _Settings();
      answers = [];
    });

    Future<void> pumpHost(WidgetTester tester, {String lang = 'ja'}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [hiveStorageServiceProvider.overrideWithValue(settings)],
        child: MaterialApp(
          locale: Locale(lang),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: Column(children: [
                TextButton(
                  onPressed: () async => answers.add(await ensureAiNoticeAccepted(context, ref)),
                  child: const Text('battle'),
                ),
                TextButton(
                  onPressed: () => showAiNotice(context),
                  child: const Text('profile'),
                ),
              ]),
            ),
          ),
        ),
      ));
    }

    Future<void> tap(WidgetTester tester, String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    testWidgets('first time: the notice, word for word as agreed (Japanese)', (tester) async {
      await pumpHost(tester);
      await tap(tester, 'battle');
      for (final line in _jaLines) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
      expect(answers, isEmpty);
    });

    testWidgets('English', (tester) async {
      await pumpHost(tester, lang: 'en');
      await tap(tester, 'battle');
      for (final line in _enLines) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
    });

    testWidgets('キャンセル: nothing may be sent, nothing saved, and it asks again', (tester) async {
      await pumpHost(tester);
      await tap(tester, 'battle');
      await tap(tester, 'キャンセル');
      expect(answers, [false]);
      expect(settings.values, isEmpty);

      await tap(tester, 'battle');
      expect(find.text('同意して続ける'), findsOneWidget);
    });

    testWidgets('tapping outside the notice counts as キャンセル', (tester) async {
      await pumpHost(tester);
      await tap(tester, 'battle');
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(answers, [false]);
      expect(settings.values, isEmpty);
    });

    testWidgets('同意して続ける: go ahead, saved, and not asked again', (tester) async {
      await pumpHost(tester);
      await tap(tester, 'battle');
      await tap(tester, '同意して続ける');
      expect(answers, [true]);
      expect(settings.values, {aiNoticeSettingKey: aiNoticeVersion});

      await tap(tester, 'battle');
      expect(find.text('同意して続ける'), findsNothing);
      expect(answers, [true, true]);
    });

    testWidgets('an answer to an older notice asks again', (tester) async {
      settings.values[aiNoticeSettingKey] = aiNoticeVersion - 1;
      await pumpHost(tester);
      await tap(tester, 'battle');
      expect(find.text('同意して続ける'), findsOneWidget);
    });

    testWidgets('from the Profile tab: the same notice with 閉じる only', (tester) async {
      await pumpHost(tester);
      await tap(tester, 'profile');
      for (final line in _jaLines.take(8)) {
        expect(find.text(line), findsOneWidget, reason: line);
      }
      expect(find.text('閉じる'), findsOneWidget);
      expect(find.text('キャンセル'), findsNothing);
      expect(find.text('同意して続ける'), findsNothing);

      await tap(tester, '閉じる');
      expect(find.text('AIへの送信について'), findsNothing);
      expect(settings.values, isEmpty);
    });
  });

  group('the 戦史 detail screen: 「戦記を生成」', () {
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

    testWidgets('no chronicle is asked for before 同意して続ける', (tester) async {
      final settings = _Settings();
      late _Chronicles chronicles;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
          currentUserModelProvider.overrideWith(
              (ref) async => UserModel.fromJson({'uid': 'u1', 'subscriptionTier': 'free'})),
          battleRecordsProvider.overrideWith((ref) async => [record]),
          warHistoriesProvider.overrideWith((ref) async => <WarHistoryModel>[]),
          hiveStorageServiceProvider.overrideWithValue(settings),
          warHistoryControllerProvider.overrideWith((ref) => chronicles = _Chronicles(ref)),
        ],
        child: const MaterialApp(
          locale: Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: WarHistoryDetailScreen(recordId: 'r1'),
        ),
      ));
      await tester.pumpAndSettle();

      final generate =
          find.descendant(of: find.byType(PrimaryButton), matching: find.text('戦記を生成'));
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(generate);
      expect(find.text('AIへの送信について'), findsOneWidget);
      await tap(find.text('キャンセル'));
      expect(chronicles.calls, 0);

      await tap(generate);
      await tap(find.text('同意して続ける'));
      expect(chronicles.calls, 1);

      await tap(generate);
      expect(find.text('AIへの送信について'), findsNothing);
      expect(chronicles.calls, 2);
    });
  });
}
