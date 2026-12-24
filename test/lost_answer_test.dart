// Every call to the server comes to an end. On Android, Google's library keeps
// it to itself when the connection fails while the answer is arriving (until
// its version 23.0.1). Until 24 Dec 2026 a battle whose answer broke off left
// the player with the wheel for ever: no result, no message.
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';
import 'dart:io';

import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/battle/screens/battle_screen.dart';
import 'package:strategy_game/features/battle/widgets/general_staff_overlay.dart';
import 'package:strategy_game/features/home/home_providers.dart';
import 'package:strategy_game/features/pvp/pvp_providers.dart';
import 'package:strategy_game/features/reports/ai_report_sheet.dart';
import 'package:strategy_game/features/scenario_selection/scenario_providers.dart';
import 'package:strategy_game/features/settings/settings_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/features/war_history/war_history_providers.dart';
import 'package:strategy_game/models/battle_record_model.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/race_model.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/services/ads/ad_service.dart';
import 'package:strategy_game/services/analytics/analytics_service.dart';
import 'package:strategy_game/services/auth/auth_service.dart';
import 'package:strategy_game/services/battle_api/battle_api_service.dart';
import 'package:strategy_game/services/battle_api/cloud_functions_battle_service.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';
import 'package:strategy_game/services/purchase/iap_purchase_service.dart';
import 'package:strategy_game/services/purchase/purchase_service.dart';
import 'package:strategy_game/services/server_call.dart';

import 'battle_screen_test.dart' show SlowJudge, sendStrategy, settle;
import 'purchase_service_test.dart' show FakeStore, purchase;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    FirebaseFunctionsPlatform.instance = _server;
  });
  setUp(
    () => _server
      ..calls.clear()
      ..answer = null,
  );

  group('a call', () {
    testWidgets('brings the answer', (tester) async {
      _server.answer = () async => {'ticketsAdded': 1};
      expect(
        await callServer(
          'claimDailyReward',
          data: {'a': 1},
          limit: const Duration(seconds: 5),
        ),
        {'ticketsAdded': 1},
      );
      final call = _server.calls.single;
      expect(call.name, 'claimDailyReward');
      expect(call.data, {'a': 1});
      expect(call.limit, const Duration(seconds: 5));
    });

    testWidgets('has a minute if nothing else is said', (tester) async {
      _server.answer = () async => null;
      expect(await callServer('skipAd'), isNull);
      expect(_server.calls.single, (
        name: 'skipAd',
        data: null,
        limit: const Duration(minutes: 1),
      ));
    });

    testWidgets("brings the server's refusal as it is", (tester) async {
      _server.answer = () async =>
          // ignore: invalid_use_of_protected_member
          throw FirebaseFunctionsException(
            code: 'failed-precondition',
            message: 'Not enough tickets to skip.',
          );
      await expectLater(
        callServer('skipAd'),
        throwsA(
          isA<FirebaseFunctionsException>()
              .having((e) => e.code, 'code', 'failed-precondition')
              .having((e) => e.message, 'text', 'Not enough tickets to skip.'),
        ),
      );
    });

    testWidgets("without an answer: ends 10 seconds after Google's own limit", (
      tester,
    ) async {
      Object? error;
      unawaited(
        callServer(
          'skipAd',
          limit: const Duration(seconds: 30),
        ).then<void>((_) {}, onError: (Object e) => error = e),
      );
      await tester.pump(const Duration(seconds: 39));
      expect(error, isNull);
      await tester.pump(const Duration(seconds: 1));
      expect(error, isA<TimeoutException>());
    });

    testWidgets('that ends late, but within its time: brings the answer', (
      tester,
    ) async {
      final answer = Completer<Object?>();
      _server.answer = () => answer.future;
      Object? got;
      unawaited(
        callServer(
          'skipAd',
          limit: const Duration(seconds: 30),
        ).then((a) => got = a),
      );
      await tester.pump(const Duration(seconds: 39));
      answer.complete('here');
      await tester.pump();
      expect(got, 'here');
    });

    for (final (what, end) in <(String, void Function(Completer<Object?>))>[
      ('an answer', (answer) => answer.complete('here')),
      ('an error', (answer) => answer.completeError(StateError('late'))),
    ]) {
      testWidgets('$what after its time disturbs nobody', (tester) async {
        final answer = Completer<Object?>();
        _server.answer = () => answer.future;
        final ends = <Object?>[];
        unawaited(callServer('skipAd').then<void>(ends.add, onError: ends.add));
        await tester.pump(const Duration(seconds: 70));
        expect(ends, [isA<TimeoutException>()]);
        end(answer);
        await tester.pump();
        expect(ends, hasLength(1));
      });
    }

    test('is the only way to the server', () {
      final files = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .where((file) => file.readAsStringSync().contains('httpsCallable'))
          .map((file) => file.path.replaceAll(r'\', '/'));
      expect(files, ['lib/services/server_call.dart']);
    });
  });

  /// [ask]s the server, which never answers. Gives what the app makes of it
  /// when the wait is over: 10 seconds after Google's own [limit].
  Future<T> withoutAnswer<T>(
    WidgetTester tester,
    String function,
    int limit,
    Future<T> Function() ask,
  ) async {
    late T result;
    var over = false;
    unawaited(
      ask().then((r) {
        result = r;
        over = true;
      }),
    );
    await tester.pump();
    expect(_server.calls.single.name, function);
    expect(_server.calls.single.limit, Duration(seconds: limit));
    await tester.pump(Duration(seconds: limit + 9));
    expect(over, isFalse);
    await tester.pump(const Duration(seconds: 1));
    expect(over, isTrue, reason: 'it would wait for ever');
    return result;
  }

  group('without an answer', () {
    testWidgets('the daily ticket: not claimed, it can be tried again', (
      tester,
    ) async {
      final app = _app();
      final home = app.read(homeControllerProvider.notifier);
      expect(
        await withoutAnswer(
          tester,
          'claimDailyReward',
          60,
          home.claimDailyReward,
        ),
        isNull,
      );
      expect(app.read(homeControllerProvider).isClaimingReward, isFalse);
    });

    testWidgets('a chronicle: says so', (tester) async {
      final app = _app();
      final history = app.read(warHistoryControllerProvider.notifier);
      expect(
        await withoutAnswer(
          tester,
          'generateWarHistory',
          120,
          () => history.generateWarChronicle(_record),
        ),
        isNull,
      );
      final state = app.read(warHistoryControllerProvider);
      expect(state.isGenerating, isFalse);
      expect(state.error, 'err_chronicle_failed');
    });

    testWidgets('the choice for the scenario pack: says so', (tester) async {
      final app = _app();
      final pack = app.read(scenarioUnlockControllerProvider.notifier);
      expect(
        await withoutAnswer(
          tester,
          'chooseScenarioPack',
          60,
          () => pack.choosePackScenarios(['s1', 's2']),
        ),
        isFalse,
      );
      expect(_server.calls.single.data, {
        'scenarioIds': ['s1', 's2'],
      });
      final state = app.read(scenarioUnlockControllerProvider);
      expect(state.isUnlocking, isFalse);
      expect(state.error, 'err_pack_choice_failed');
    });

    testWidgets('a purchase: is left open and sent again later', (
      tester,
    ) async {
      final store = FakeStore()..onBuy = (id) => purchase(id, 'p1');
      final shop = IapPurchaseService(uid: 'u', store: store);
      await shop.initialize();
      final outcome = await withoutAnswer(
        tester,
        'validatePurchase',
        60,
        () => shop.purchaseProduct(ProductIds.tickets10),
      );
      expect(outcome.status, PurchaseOutcomeStatus.retryLater);
      expect(store.consumed, isEmpty);
      expect(store.completed, isEmpty);
      shop.dispose();
    });

    testWidgets('a report of an AI text: says so', (tester) async {
      expect(
        await withoutAnswer(
          tester,
          'reportAiContent',
          60,
          () => sendAiReportToServer({'kind': 'battle'}),
        ),
        AiReportResult.failed,
      );
      expect(_server.calls.single.data, {'kind': 'battle'});
    });

    testWidgets('deleting the account: the data and the sign-in stay', (
      tester,
    ) async {
      final done = <String>[];
      final app = _app(done);
      final settings = app.read(settingsControllerProvider.notifier);
      expect(
        await withoutAnswer(
          tester,
          'deleteAccount',
          60,
          settings.deleteAccount,
        ),
        isFalse,
      );
      expect(app.read(settingsControllerProvider).isClearingData, isFalse);
      expect(done, isEmpty);
    });

    testWidgets('looking for an opponent: says so', (tester) async {
      final app = _app();
      await tester.pump();
      final search = app.read(pvpMatchmakingControllerProvider.notifier);
      expect(
        await withoutAnswer(
          tester,
          'findOrCreatePvpMatch',
          30,
          search.findOrCreateMatch,
        ),
        isNull,
      );
      final state = app.read(pvpMatchmakingControllerProvider);
      expect(state.isSearching, isFalse);
      expect(state.error, 'err_matchmaking_failed');
    });

    testWidgets('a strategy against another player: says so', (tester) async {
      final app = _app();
      await tester.pump();
      app.listen(pvpBattleControllerProvider, (_, _) {});
      final battle = app.read(pvpBattleControllerProvider.notifier);
      expect(
        await withoutAnswer(
          tester,
          'submitPvpStrategy',
          30,
          () => battle.submitStrategy('m1', 'Hold the ridge.'),
        ),
        isFalse,
      );
      final state = app.read(pvpBattleControllerProvider);
      expect(state.isSubmitting, isFalse);
      expect(state.error, 'err_submit_failed');
    });
  });

  group('a battle without an answer', () {
    Finder sendButton() => find.byType(ElevatedButton);
    bool canSend(WidgetTester tester) =>
        tester.widget<ElevatedButton>(sendButton()).onPressed != null;

    Future<void> close(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 3));
    }

    for (final (lang, mode, message) in const [
      ('ja', 'normal', 'バトルに失敗しました。もう一度お試しください。'),
      ('en', 'normal', 'Battle failed. Please try again.'),
      ('ja', 'tabletop', 'バトルに失敗しました。もう一度お試しください。'),
    ]) {
      testWidgets('says so, and the same strategy can be sent again '
          '($mode, $lang)', (tester) async {
        await sendStrategy(
          tester,
          lang,
          mode,
          cost: mode == 'normal' ? 1 : 0,
          tickets: 3,
          judge: _RealCall(),
          more: [adServiceProvider.overrideWithValue(_NoAds())],
        );
        expect(_server.calls.single.name, 'submitBattle');
        expect(_server.calls.single.limit, const Duration(seconds: 90));
        await tester.pump(const Duration(seconds: 98));
        expect(canSend(tester), isFalse);
        expect(find.byType(SnackBar), findsNothing);

        await tester.pump(const Duration(seconds: 1));
        await settle(tester);
        expect(find.text(message), findsOneWidget);
        expect(canSend(tester), isTrue);
        expect(find.text('Hold the ridge.'), findsOneWidget);

        await tester.ensureVisible(sendButton());
        await tester.tap(sendButton());
        await settle(tester);
        expect(_server.calls, hasLength(2));
        await close(tester);
      });
    }

    for (final (what, end) in <(String, void Function(Completer<Object?>))>[
      ('no answer', (answer) {}),
      ('a late answer', (answer) => answer.complete(_victory)),
      (
        'a late refusal',
        (answer) => answer.completeError(
          // ignore: invalid_use_of_protected_member
          FirebaseFunctionsException(code: 'internal', message: 'AI error'),
        ),
      ),
    ]) {
      testWidgets('that the player has left, $what: nothing more happens', (
        tester,
      ) async {
        final answer = Completer<Object?>();
        _server.answer = () => answer.future;
        await sendStrategy(
          tester,
          'ja',
          'normal',
          tickets: 3,
          judge: _RealCall(),
          more: [analyticsServiceProvider.overrideWithValue(_NoAnalytics())],
        );
        expect(_server.calls.single.name, 'submitBattle');
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .pushReplacement(
              MaterialPageRoute<void>(builder: (_) => const Scaffold()),
            );
        await settle(tester);
        expect(find.byType(BattleScreen, skipOffstage: false), findsNothing);
        end(answer);
        await tester.pump(const Duration(seconds: 100));
        await settle(tester);
        expect(find.byType(SnackBar), findsNothing);
        expect(find.byType(Scaffold), findsOneWidget);
        await close(tester);
      });
    }

    testWidgets('for the skip of an ad before it: the battle starts', (
      tester,
    ) async {
      final judge = await sendStrategy(
        tester,
        'ja',
        'practice',
        practiceBattlesBefore: 2,
      );
      await tester.tap(find.text('スキップ（チケット-1）'));
      await settle(tester);
      expect(_server.calls.single.name, 'skipAd');
      await tester.pump(const Duration(seconds: 68));
      expect(judge.battles, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(judge.battles, 1);
      await close(tester);
    });

    testWidgets('for the skip while it is judged: the battle goes on', (
      tester,
    ) async {
      final judge = await sendStrategy(
        tester,
        'ja',
        'tabletop',
        more: [adServiceProvider.overrideWithValue(_NoAds())],
      );
      await tester.tap(
        find.descendant(
          of: find.byType(GeneralStaffOverlay),
          matching: find.text('スキップ（チケット-1）'),
        ),
      );
      await settle(tester);
      expect(_server.calls.single.name, 'skipAd');
      await tester.pump(const Duration(seconds: 70));
      expect(find.byType(SnackBar), findsNothing);
      expect(judge.battles, 1);
      expect(find.text('スキップ（チケット-1）'), findsOneWidget);
      await close(tester);
    });
  });
}

/// One for all tests: FirebaseFunctions keeps the first one it gets.
final _server = _Server();

/// The server. It never answers, unless a test gives it an [answer].
class _Server extends FirebaseFunctionsPlatform {
  _Server() : super(null, 'us-central1');

  /// What it was asked, and Google's own time limit.
  final calls = <({String name, Object? data, Duration limit})>[];
  Future<Object?> Function()? answer;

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
  Future<dynamic> call([Object? parameters]) {
    _server.calls.add((name: name!, data: parameters, limit: options.timeout));
    return _server.answer?.call() ?? Completer<Object?>().future;
  }
}

/// The battle as the app sends it.
class _RealCall extends SlowJudge {
  @override
  Future<BattleResponse> submitBattle(BattleRequest request) =>
      CloudFunctionsBattleService().submitBattle(request);
}

/// The app without its pages. What it does to the account's data goes into
/// [done].
ProviderContainer _app([List<String>? done]) {
  final app = ProviderContainer(
    overrides: [
      hiveStorageServiceProvider.overrideWithValue(_Phone(done ?? [])),
      authServiceProvider.overrideWithValue(_Auth(done ?? [])),
      authStateChangesProvider.overrideWith((ref) => Stream.value(_Player())),
      currentUserModelProvider.overrideWith(
        (ref) async => UserModel.empty('u'),
      ),
      currentRaceProvider.overrideWithValue(
        RaceModel(
          id: 'r1',
          raceName: '鉄の軍団',
          worldviewKey: '1830_fantasy',
          stats: const {'strength': 5},
          createdAt: DateTime(2026, 12, 24),
        ),
      ),
      gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
      localeProvider.overrideWith((ref) => const Locale('ja')),
      analyticsServiceProvider.overrideWithValue(_NoAnalytics()),
    ],
  );
  addTearDown(app.dispose);
  app.listen(authStateChangesProvider, (_, _) {});
  return app;
}

const _victory = <String, dynamic>{
  'reportText': '夜明けまで尾根を守り抜いた。',
  'outcome': 'win',
  'shortSummary': '勝利',
  'ticketsConsumed': 1,
};

final _record = BattleRecordModel(
  id: 'b1',
  scenarioId: 'scenario_001',
  gameMode: 'normal',
  playerStrategy: '高地に弓兵を置く',
  aiReport: '夜明けまで尾根を守り抜いた。',
  playerStats: const {'strength': 5},
  outcome: 'win',
  createdAt: DateTime(2026, 12, 24, 9),
  isFavorite: false,
  scenarioTitle: '初出撃',
  worldviewKey: '1830_fantasy',
);

class _Phone extends HiveStorageService {
  _Phone(this.done);
  final List<String> done;

  @override
  dynamic getSetting(String key, {dynamic defaultValue}) => defaultValue;

  @override
  Future<void> clearAll() async => done.add('cleared');
}

class _Auth implements AuthService {
  _Auth(this.done);
  final List<String> done;

  @override
  Future<void> signOut() async => done.add('signed out');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Player implements User {
  @override
  String get uid => 'u';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoAds implements AdService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _NoAnalytics implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
