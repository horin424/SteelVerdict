// The full-screen ad that a player can choose before a practice battle and
// while a tabletop battle is being judged. Until 24 Dec 2026 the app wanted to
// show it in the same moment it asked Google for it, so the first tap on
// 「広告を見る（無料）」 never brought one.
//
// The ad plugin's messages end here instead of on a phone, and Google answers
// when a test says so.
// ignore_for_file: depend_on_referenced_packages
import 'dart:async';

import 'package:cloud_functions_platform_interface/cloud_functions_platform_interface.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_core_platform_interface/test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// ignore: implementation_imports
import 'package:google_mobile_ads/src/ad_instance_manager.dart'
    show instanceManager;
import 'package:strategy_game/features/battle/screens/battle_screen.dart';
import 'package:strategy_game/features/battle/widgets/general_staff_overlay.dart';
import 'package:strategy_game/features/home/home_providers.dart';
import 'package:strategy_game/services/ads/admob_ad_service.dart';
import 'package:strategy_game/services/battle_api/battle_api_service.dart';
import 'package:strategy_game/services/remote_config/remote_config_service.dart';
import 'package:strategy_game/services/sound/sound_service.dart';

import 'battle_screen_test.dart' show SlowJudge, sendStrategy, settle;

const _watch = '広告を見る（無料）';
const _skip = 'スキップ（チケット-1）';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late _Google google;
  late DateTime time;

  setUp(() {
    time = DateTime(2026, 12, 24, 19);
    google = _Google(messenger);
  });
  tearDown(
    () => messenger.setMockMethodCallHandler(instanceManager.channel, null),
  );

  AdMobAdService openAds() => AdMobAdService(
    remoteConfigService: _RemoteConfig(),
    soundService: _Silence(),
    now: () => time,
  );

  /// Shows an ad that has to be there already: no time passes.
  Future<void> showNow(WidgetTester tester, AdMobAdService ads) async {
    unawaited(ads.showInterstitialAd(stillWanted: () => true));
    await tester.pump();
  }

  group('the ad', () {
    testWidgets('is waited for, then shown', (tester) async {
      unawaited(openAds().showInterstitialAd());
      await tester.pump(const Duration(seconds: 3));
      expect(google.asked, hasLength(1));
      expect(google.shown, isEmpty);

      await google.sendsAd(tester);
      expect(google.shown, google.asked);
    });

    testWidgets('is there at once if it was asked for earlier', (tester) async {
      final ads = openAds();
      unawaited(ads.loadInterstitialAd());
      await tester.pump();
      await google.sendsAd(tester);
      expect(ads.isInterstitialAdLoaded, isTrue);

      await showNow(tester, ads);
      expect(google.asked, hasLength(1));
      expect(google.shown, google.asked);
    });

    testWidgets('is not asked for twice while it is on its way', (
      tester,
    ) async {
      final ads = openAds();
      unawaited(ads.loadInterstitialAd());
      await tester.pump(const Duration(seconds: 1));
      unawaited(ads.showInterstitialAd());
      await tester.pump(const Duration(seconds: 1));
      expect(google.asked, hasLength(1));

      await google.sendsAd(tester);
      expect(google.shown, google.asked);
    });

    testWidgets('Google has none: the wait is over, the next time it is asked '
        'for again', (tester) async {
      final ads = openAds();
      var over = false;
      unawaited(ads.showInterstitialAd().then((_) => over = true));
      await tester.pump(const Duration(seconds: 1));
      expect(over, isFalse);
      await google.hasNone(tester);
      expect(over, isTrue);
      expect(google.shown, isEmpty);

      unawaited(ads.showInterstitialAd());
      await tester.pump();
      expect(google.asked, hasLength(2));
      await google.sendsAd(tester);
      expect(google.shown, [google.asked.last]);
    });

    testWidgets('no answer: nobody waits longer than 8 seconds, and an ad that '
        'comes later is kept for the next time', (tester) async {
      final ads = openAds();
      var over = false;
      unawaited(ads.showInterstitialAd().then((_) => over = true));
      await tester.pump(const Duration(seconds: 7));
      expect(over, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(over, isTrue);

      await google.sendsAd(tester);
      expect(google.shown, isEmpty, reason: 'the battle has started by now');
      await showNow(tester, ads);
      expect(google.asked, hasLength(1));
      expect(google.shown, google.asked);
    });

    testWidgets('never an answer: after a minute it is asked for anew', (
      tester,
    ) async {
      final ads = openAds();
      unawaited(ads.loadInterstitialAd());
      await tester.pump(const Duration(seconds: 61));
      unawaited(ads.loadInterstitialAd());
      await tester.pump();
      expect(google.asked, hasLength(2));

      // Both answers come after all: one ad is enough.
      await google.sendsAd(tester);
      await google.says(tester, 'onAdLoaded', google.asked.first);
      expect(google.thrownAway, [google.asked.last]);
      await showNow(tester, ads);
      expect(google.shown, [google.asked.first]);
    });

    testWidgets('two taps: it opens once', (tester) async {
      final ads = openAds();
      unawaited(ads.showInterstitialAd());
      unawaited(ads.showInterstitialAd());
      await tester.pump();
      await google.sendsAd(tester);
      expect(google.asked, hasLength(1));
      expect(google.shown, hasLength(1));
    });

    for (final (end, event) in const [
      ('closed', 'onAdDismissedFullScreenContent'),
      ('it cannot be shown', 'onFailedToShowFullScreenContent'),
    ]) {
      testWidgets('$end: thrown away, and the next one is asked for', (
        tester,
      ) async {
        final ads = openAds();
        unawaited(ads.showInterstitialAd());
        await tester.pump();
        await google.sendsAd(tester);
        final first = google.shown.single;

        await google.says(tester, event, first);
        expect(google.thrownAway, [first]);
        expect(ads.isInterstitialAdLoaded, isFalse);
        expect(google.asked, hasLength(2));
        await google.sendsAd(tester);
        await showNow(tester, ads);
        expect(google.shown, google.asked);
      });
    }

    // https://developers.google.com/admob/android/interstitial: "ads expire
    // after an hour".
    testWidgets('is good for an hour', (tester) async {
      final ads = openAds();
      unawaited(ads.loadInterstitialAd());
      await tester.pump();
      await google.sendsAd(tester);
      time = time.add(const Duration(minutes: 59));
      unawaited(ads.loadInterstitialAd());
      await tester.pump();
      expect(google.asked, hasLength(1));

      time = time.add(const Duration(minutes: 2));
      unawaited(ads.showInterstitialAd());
      await tester.pump();
      expect(google.thrownAway, [google.asked.first]);
      expect(google.shown, isEmpty);
      expect(google.asked, hasLength(2));
      await google.sendsAd(tester);
      expect(google.shown, [google.asked.last]);
    });

    testWidgets('comes too late: kept for the next time', (tester) async {
      final ads = openAds();
      var wanted = true;
      unawaited(ads.showInterstitialAd(stillWanted: () => wanted));
      await tester.pump(const Duration(seconds: 1));
      wanted = false;
      await google.sendsAd(tester);
      expect(google.shown, isEmpty);

      await showNow(tester, ads);
      expect(google.asked, hasLength(1));
      expect(google.shown, google.asked);
    });

    // Google allows no ads over other apps or the home screen.
    for (final leave in const [
      [AppLifecycleState.inactive, AppLifecycleState.hidden],
      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ],
    ]) {
      testWidgets('comes while the player is in another app '
          '(${leave.last.name}): kept', (tester) async {
        void phoneReports(Iterable<AppLifecycleState> states) =>
            states.forEach(tester.binding.handleAppLifecycleStateChanged);
        final ads = openAds();
        phoneReports([AppLifecycleState.resumed]);
        unawaited(ads.showInterstitialAd());
        await tester.pump(const Duration(seconds: 1));
        phoneReports(leave);
        await google.sendsAd(tester);
        expect(google.shown, isEmpty);

        phoneReports(leave.reversed.skip(1));
        phoneReports([AppLifecycleState.resumed]);
        await tester.pump(const Duration(seconds: 1));
        expect(google.shown, isEmpty, reason: 'the battle has started by now');
        await showNow(tester, ads);
        expect(google.asked, hasLength(1));
        expect(google.shown, google.asked);
      });
    }
  });

  /// Opens a battle and sends the first strategy. The ad service is the real
  /// one.
  Future<_Judge> battle(
    WidgetTester tester,
    String mode, {
    int practiceBattlesBefore = 0,
  }) async {
    final judge = _Judge();
    await sendStrategy(
      tester,
      'ja',
      mode,
      practiceBattlesBefore: practiceBattlesBefore,
      judge: judge,
      more: [adServiceProvider.overrideWith((ref) => openAds())],
    );
    return judge;
  }

  Finder sendButton() => find.byType(ElevatedButton);

  Future<void> sendAgain(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5)); // the last message goes
    await settle(tester);
    await tester.ensureVisible(sendButton());
    await tester.tap(sendButton());
    await settle(tester);
  }

  /// The page shows that it is busy, and nothing can be sent.
  void expectBusy(WidgetTester tester) {
    expect(tester.widget<ElevatedButton>(sendButton()).onPressed, isNull);
    expect(
      find.descendant(
        of: sendButton(),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
  }

  /// Lets every wait run out, so that none is left at the end of a test.
  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
    expect(tester.takeException(), isNull);
  }

  Future<void> leavePage(WidgetTester tester) async {
    tester
        .state<NavigatorState>(find.byType(Navigator).first)
        .pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        );
    await settle(tester);
    expect(find.byType(BattleScreen, skipOffstage: false), findsNothing);
  }

  group('before a practice battle', () {
    testWidgets('it is asked for one battle earlier, and the first tap shows '
        'it', (tester) async {
      final judge = await battle(tester, 'practice');
      expect(google.asked, isEmpty);
      await judge.fails(tester);
      await sendAgain(tester);
      expect(google.asked, hasLength(1));
      await google.sendsAd(tester);
      await judge.fails(tester);

      await sendAgain(tester); // the third
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(google.shown, isEmpty);
      expect(judge.battles, 2);
      await tester.tap(find.text(_watch));
      await settle(tester);
      expect(google.shown, google.asked);
      expect(judge.battles, 3);
      await close(tester);
    });

    testWidgets('not there yet: the page waits, then shows it, then sends the '
        'battle', (tester) async {
      final judge = await battle(tester, 'practice', practiceBattlesBefore: 2);
      await tester.tap(find.text(_watch));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expectBusy(tester);
      expect(judge.battles, 0);

      await google.sendsAd(tester);
      expect(google.shown, google.asked);
      expect(judge.battles, 1);
      expectBusy(tester);
      await judge.fails(tester);
      expect(tester.widget<ElevatedButton>(sendButton()).onPressed, isNotNull);
      await close(tester);
    });

    testWidgets('Google has none: the battle starts', (tester) async {
      final judge = await battle(tester, 'practice', practiceBattlesBefore: 2);
      await tester.tap(find.text(_watch));
      await settle(tester);
      expect(judge.battles, 0);
      await google.hasNone(tester);
      expect(judge.battles, 1);
      expect(google.shown, isEmpty);
      await close(tester);
    });

    testWidgets('no answer: the battle starts all the same', (tester) async {
      final judge = await battle(tester, 'practice', practiceBattlesBefore: 2);
      await tester.tap(find.text(_watch));
      await settle(tester); // one second
      await tester.pump(const Duration(seconds: 6));
      expect(judge.battles, 0);
      await tester.pump(const Duration(seconds: 2));
      expect(judge.battles, 1);
      await close(tester);
    });

    testWidgets('the page is left while it waits: no ad, no battle', (
      tester,
    ) async {
      final judge = await battle(tester, 'practice', practiceBattlesBefore: 2);
      await tester.tap(find.text(_watch));
      await settle(tester);
      await leavePage(tester);
      await google.sendsAd(tester);
      await settle(tester);
      expect(google.shown, isEmpty);
      expect(judge.battles, 0);
      await close(tester);
    });

    testWidgets('skipped for a ticket: no ad', (tester) async {
      await server.start();
      final judge = await battle(tester, 'practice', practiceBattlesBefore: 2);
      await tester.tap(find.text(_skip));
      await settle(tester);
      expect(server.calls, ['skipAd']);
      expect(judge.battles, 1);
      expect(google.shown, isEmpty);
      await close(tester);
    });

    testWidgets(
      'the server cannot be reached for the skip: the battle starts',
      (tester) async {
        await server.start(breaks: true);
        final judge = await battle(
          tester,
          'practice',
          practiceBattlesBefore: 2,
        );
        await tester.tap(find.text(_skip));
        await settle(tester);
        expect(server.calls, ['skipAd']);
        expect(judge.battles, 1);
        await judge.fails(tester);
        expect(
          tester.widget<ElevatedButton>(sendButton()).onPressed,
          isNotNull,
        );
        await close(tester);
      },
    );

    testWidgets('no ticket to skip it with: the app says so, and asks again '
        'the next time', (tester) async {
      await server.start(refusal: 'Not enough tickets to skip.');
      final judge = await battle(tester, 'practice', practiceBattlesBefore: 1);
      await google.sendsAd(tester);
      await judge.fails(tester);
      await sendAgain(tester);
      await tester.tap(find.text(_skip));
      await settle(tester);
      expect(server.calls, ['skipAd']);
      expect(find.text('スキップするチケットが足りません。'), findsOneWidget);
      expect(google.shown, isEmpty, reason: 'the player has not chosen it');
      expect(judge.battles, 1);

      await sendAgain(tester);
      await tester.tap(find.text(_watch));
      await settle(tester);
      expect(google.shown, google.asked);
      expect(judge.battles, 2);
      await close(tester);
    });
  });

  group('the choice before practice battles', () {
    Finder choice() => find.byType(AlertDialog);

    // It came before the third, the fifth, the seventh battle: the battle that
    // goes on after the choice was counted a second time.
    for (final button in [_watch, _skip]) {
      testWidgets('comes before every third one ($button)', (tester) async {
        await server.start();
        final judge = await battle(tester, 'practice');
        final before = <int>[];
        var ads = 0;
        for (var number = 1; number <= 9; number++) {
          if (number > 1) await sendAgain(tester);
          if (choice().evaluate().isNotEmpty) {
            before.add(number);
            await tester.tap(find.text(button));
            await settle(tester);
            if (button == _watch) {
              await google.says(
                tester,
                'onAdDismissedFullScreenContent',
                google.shown.last,
              );
            }
          }
          expect(judge.battles, number);
          if (google.asked.length > ads) {
            await google.sendsAd(tester);
            ads++;
          }
          await judge.fails(tester);
        }
        expect(before, [3, 6, 9]);
        expect(google.shown, hasLength(button == _watch ? 3 : 0));
        expect(server.calls, hasLength(button == _skip ? 3 : 0));
        await close(tester);
      });
    }

    testWidgets('closed with Back on Android: no battle, it comes again', (
      tester,
    ) async {
      final judge = await battle(tester, 'practice', practiceBattlesBefore: 2);
      expect(choice(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(choice(), findsNothing);
      await sendAgain(tester);
      expect(choice(), findsOneWidget);
      expect(judge.battles, 0);
      await close(tester);
    });

    testWidgets('the page left while the ad is on its way: it comes again on '
        'the next page', (tester) async {
      final judge = await battle(tester, 'practice', practiceBattlesBefore: 2);
      await tester.tap(find.text(_watch));
      await settle(tester);
      await leavePage(tester);
      await google.sendsAd(tester);
      expect(google.shown, isEmpty);
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const BattleScreen(scenarioId: 's2', gameMode: 'practice'),
            ),
          );
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Hold the ridge.');
      await sendAgain(tester);
      expect(choice(), findsOneWidget);
      expect(judge.battles, 0);
      await close(tester);
    });
  });

  group('while a tabletop battle is judged', () {
    /// The only button there: a skip would cost a ticket and change nothing.
    Finder watch() => find.descendant(
      of: find.byType(GeneralStaffOverlay),
      matching: find.bySubtype<TextButton>(),
    );
    bool canBeTapped(WidgetTester tester) =>
        tester.widget<TextButton>(watch()).onPressed != null;

    testWidgets('it is asked for when the battle starts, and the tap shows it '
        'at once', (tester) async {
      final judge = await battle(tester, 'tabletop');
      expect(google.asked, hasLength(1));
      await google.sendsAd(tester);
      expect(google.shown, isEmpty, reason: 'only if the player wants it');

      await tester.tap(find.text(_watch));
      await settle(tester);
      expect(google.shown, google.asked);
      expect(judge.battles, 1);
      await close(tester);
    });

    testWidgets('not there yet: the button shows that it is coming', (
      tester,
    ) async {
      await battle(tester, 'tabletop');
      expect(canBeTapped(tester), isTrue);
      final wheel = find.descendant(
        of: watch(),
        matching: find.byType(CircularProgressIndicator),
      );
      expect(wheel, findsNothing);
      await tester.tap(find.text(_watch));
      await settle(tester);
      expect(wheel, findsOneWidget);
      expect(canBeTapped(tester), isFalse);

      await google.sendsAd(tester);
      expect(google.shown, google.asked);
      await settle(tester);
      expect(wheel, findsNothing);
      expect(canBeTapped(tester), isTrue);
      await close(tester);
    });

    testWidgets('the battle is over first: no ad over the result, it is kept '
        'for the next one', (tester) async {
      final judge = await battle(tester, 'tabletop');
      await tester.tap(find.text(_watch));
      await settle(tester);
      await judge.fails(tester);
      await google.sendsAd(tester);
      await settle(tester);
      expect(google.shown, isEmpty);

      await sendAgain(tester);
      await tester.tap(find.text(_watch));
      await settle(tester);
      expect(google.asked, hasLength(1));
      expect(google.shown, google.asked);
      await close(tester);
    });

    testWidgets('the page is left while it waits: no ad', (tester) async {
      await battle(tester, 'tabletop');
      await tester.tap(find.text(_watch));
      await settle(tester);
      await leavePage(tester);
      await google.sendsAd(tester);
      await settle(tester);
      expect(google.shown, isEmpty);
      await close(tester);
    });
  });

  for (final mode in ['normal', 'epic', 'boss', 'history_puzzle']) {
    testWidgets('$mode: no ad is asked for', (tester) async {
      await battle(tester, mode, practiceBattlesBefore: 1);
      expect(google.asked, isEmpty);
      await close(tester);
    });
  }
}

/// The phone's side of the ad plugin. Ads are known by their numbers.
class _Google {
  _Google(TestDefaultBinaryMessenger messenger) {
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      final arguments = call.arguments;
      final ad = arguments is Map ? arguments['adId'] as int? : null;
      switch (call.method) {
        case 'MobileAds#initialize':
          return InitializationStatus({});
        case 'loadInterstitialAd':
          asked.add(ad!);
        case 'showAdWithoutView':
          shown.add(ad!);
        case 'disposeAd':
          thrownAway.add(ad!);
      }
      return null;
    });
  }

  final asked = <int>[];
  final shown = <int>[];
  final thrownAway = <int>[];

  Future<void> says(WidgetTester tester, String event, int ad) async {
    final channel = instanceManager.channel;
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('onAdEvent', {
          'adId': ad,
          'eventName': event,
          // ignore: invalid_use_of_protected_member
          'error': AdError(0, 'test', 'not now'),
          // ignore: invalid_use_of_protected_member
          'loadAdError': LoadAdError(3, 'test', 'No fill.', null),
        }),
      ),
      (_) {},
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> sendsAd(WidgetTester tester) =>
      says(tester, 'onAdLoaded', asked.last);
  Future<void> hasNone(WidgetTester tester) =>
      says(tester, 'onAdFailedToLoad', asked.last);
}

/// Judges a battle when a test says so.
class _Judge extends SlowJudge {
  Completer<BattleResponse>? _battle;

  @override
  Future<BattleResponse> submitBattle(BattleRequest request) {
    battles++;
    return (_battle = Completer()).future;
  }

  /// The battle is over without a report.
  Future<void> fails(WidgetTester tester) async {
    _battle!.completeError(StateError('no report'));
    await settle(tester);
  }
}

/// One for all tests: FirebaseFunctions keeps the first one it gets.
final server = _Server();

class _Server extends FirebaseFunctionsPlatform {
  _Server() : super(null, 'us-central1');
  final calls = <String>[];
  String? refusal;
  var breaks = false;

  Future<void> start({String? refusal, bool breaks = false}) async {
    setupFirebaseCoreMocks();
    await Firebase.initializeApp();
    FirebaseFunctionsPlatform.instance = this;
    calls.clear();
    this.refusal = refusal;
    this.breaks = breaks;
  }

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
    server.calls.add(name!);
    if (server.breaks) throw StateError('no server');
    if (server.refusal != null) {
      // ignore: invalid_use_of_protected_member
      throw FirebaseFunctionsException(
        code: 'failed-precondition',
        message: server.refusal!,
      );
    }
    return <String, dynamic>{'ticketsDeducted': 1};
  }
}

class _RemoteConfig implements RemoteConfigService {
  @override
  String getAdUnitId(String slot) => slot;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Silence implements SoundService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
