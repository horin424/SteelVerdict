// 「戦記を生成」 with fewer tickets than it costs: the server refuses, and the
// player reads why in their own language. They used to read the server's words
// ("Not enough tickets. Need 3, have 1."), in the Japanese app too.
// ignore_for_file: depend_on_referenced_packages
import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/app.dart' show appScaffoldMessengerKey;
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/utils/error_messages.dart';
import 'package:strategy_game/core/widgets/primary_button.dart';
import 'package:strategy_game/features/ai_notice/ai_notice_dialog.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/settings/settings_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/features/war_history/screens/war_history_detail_screen.dart';
import 'package:strategy_game/features/war_history/war_history_providers.dart';
import 'package:strategy_game/models/battle_record_model.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/models/war_history_model.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';

/// The server. It refuses every call with [refusal].
class _Server extends FirebaseFunctionsPlatform {
  _Server() : super(null, 'us-central1');
  final calls = <String>[];
  var refusal = '';

  @override
  FirebaseFunctionsPlatform delegateFor({
    FirebaseApp? app,
    required String region,
  }) => this;

  @override
  HttpsCallablePlatform httpsCallable(
    String? origin,
    String name,
    HttpsCallableOptions options,
  ) => _Callable(this, origin, name, options, null);
}

class _Callable extends HttpsCallablePlatform {
  _Callable(
    super.functions,
    super.origin,
    super.name,
    super.options,
    super.uri,
  );

  @override
  Future<dynamic> call([dynamic parameters]) async {
    final server = functions as _Server;
    server.calls.add(name!);
    // ignore: invalid_use_of_protected_member
    throw FirebaseFunctionsException(
      code: 'resource-exhausted',
      message: server.refusal,
    );
  }
}

/// A phone whose player has agreed to the AI notice.
class _Settings extends HiveStorageService {
  @override
  dynamic getSetting(String key, {dynamic defaultValue}) =>
      key == aiNoticeSettingKey ? aiNoticeVersion : defaultValue;
}

final _record = BattleRecordModel(
  id: 'r1',
  scenarioId: 'scenario_001',
  gameMode: 'normal',
  playerStrategy: '高地に弓兵を置く',
  aiReport: '夜明けまで尾根を守り抜いた。',
  playerStats: const {'strength': 5},
  outcome: 'win',
  createdAt: DateTime(2026, 12, 23, 9),
  isFavorite: false,
  scenarioTitle: '初出撃',
  worldviewKey: '1830_fantasy',
);

void main() {
  // One for all tests: FirebaseFunctions keeps the first one it gets.
  final server = _Server();

  test(
    "the server's words about too few tickets become the app's own message",
    () {
      expect(
        ticketError('Not enough tickets. Need 5, have 3.'),
        'err_not_enough_tickets:5',
      );
      expect(
        ticketError('Not enough tickets. Need 12, have 0.'),
        'err_not_enough_tickets:12',
      );
      expect(ticketError('MODE_LOCKED'), isNull);
      expect(ticketError('DAILY_AI_LIMIT:100'), isNull);
      expect(ticketError(null), isNull);
    },
  );

  for (final (lang, refusal, message) in const [
    ('ja', 'Not enough tickets. Need 3, have 1.', 'チケットが足りません。3枚必要です。'),
    (
      'en',
      'Not enough tickets. Need 3, have 1.',
      'Not enough tickets. You need 3.',
    ),
    ('ja', 'DAILY_AI_LIMIT:100', '本日のAIの利用回数が上限（100回）に達しました。日本時間0時にリセットされます。'),
  ]) {
    testWidgets('a 戦記 refused with "$refusal" ($lang)', (tester) async {
      setupFirebaseCoreMocks();
      await Firebase.initializeApp();
      FirebaseFunctionsPlatform.instance = server
        ..refusal = refusal
        ..calls.clear();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hiveStorageServiceProvider.overrideWithValue(_Settings()),
            gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
            currentUserModelProvider.overrideWith(
              (ref) async => UserModel.empty('u'),
            ),
            currentRaceProvider.overrideWithValue(null),
            localeProvider.overrideWith((ref) => Locale(lang)),
            battleRecordsProvider.overrideWith((ref) async => [_record]),
            warHistoriesProvider.overrideWith(
              (ref) async => <WarHistoryModel>[],
            ),
          ],
          child: MaterialApp(
            scaffoldMessengerKey: appScaffoldMessengerKey,
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const WarHistoryDetailScreen(recordId: 'r1'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final button = find.byType(PrimaryButton).first;
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(server.calls, ['generateWarHistory']);
      expect(find.text(message), findsOneWidget);
    });
  }
}
