// What SoundService sends to the phone. The player plugin's messages end here
// instead of on a phone, and the sound files are the app's own. So do the ad
// plugin's: an ad opens and closes when a test says so.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// ignore: implementation_imports
import 'package:google_mobile_ads/src/ad_instance_manager.dart'
    show instanceManager;
import 'package:strategy_game/features/home/home_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';
import 'package:strategy_game/services/remote_config/remote_config_service.dart';
import 'package:strategy_game/services/sound/sound_service.dart';
import 'package:strategy_game/services/sound/sound_service_provider.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final sent = <MethodCall>[];
  final events = <String, MockStreamHandlerEventSink>{};
  final files = <String, String>{}; // the file in each player
  final running = <String>{}; // the players that play
  late Directory cache;

  /// The files that play right now, however loud.
  Set<String> playing() => {for (final player in running) files[player]!};

  setUpAll(() {
    cache = Directory.systemTemp.createTempSync('silent_mode_test');
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
    messenger.setMockStreamHandler(
      const EventChannel('xyz.luan/audioplayers.global/events'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers.global'),
      (call) async {
        sent.add(call);
        return null;
      },
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('xyz.luan/audioplayers'),
      (call) async {
        sent.add(call);
        final id = (call.arguments as Map)['playerId'] as String;
        if (call.method == 'create') {
          messenger.setMockStreamHandler(
            EventChannel('xyz.luan/audioplayers/events/$id'),
            MockStreamHandler.inline(onListen: (_, sink) => events[id] = sink),
          );
        }
        switch (call.method) {
          case 'setSourceUrl':
            final url = (call.arguments as Map)['url'] as String;
            files[id] = url.split('/').last;
            events[id]!.success({'event': 'audio.onPrepared', 'value': true});
          case 'resume':
            running.add(id);
          case 'pause' || 'stop' || 'release' || 'dispose':
            running.remove(id);
        }
        return null;
      },
    );
  });
  tearDownAll(() => cache.deleteSync(recursive: true));

  setUp(() {
    sent.clear();
    files.clear();
    running.clear();
  });

  Future<List<String>> startSoundOn(TargetPlatform platform) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final sound = SoundService();
    final ready = sound.init(true); // the app doesn't wait for it either
    await sound.playBgm('bgm_home.mp3');
    await ready;
    return sent.map((call) => call.method).toList();
  }

  // The plugin's own setting plays on when the phone is switched to silent. The
  // sound starts here the way it does in the app.
  test('iPhone: silent mode is respected from the first sound on', () async {
    final order = await startSoundOn(TargetPlatform.iOS);

    expect(order, containsAll(['setAudioContext', 'resume']));
    expect(
      order.indexOf('setAudioContext'),
      lessThan(order.indexOf('resume')),
      reason: 'the setting has to be there before the first sound',
    );
    final settings = sent.where((call) => call.method == 'setAudioContext');
    expect(settings.map((call) => call.arguments), [
      {'category': 'soloAmbient', 'options': <String>[]},
    ]);
  });

  test('Android: nothing changes', () async {
    final order = await startSoundOn(TargetPlatform.android);

    expect(order, contains('resume'));
    expect(order, isNot(contains('setAudioContext')));
  });

  test('quickly in and out of a battle: the home music stays', () async {
    final sound = SoundService();
    await sound.init(true);
    await sound.playBgm('bgm_home.mp3');
    sent.clear();
    final battle = sound.playBgm('bgm_battle.mp3'); // still loading when
    final home = sound.playBgm('bgm_home.mp3'); // the player is back
    await Future.wait([battle, home]);

    final started = sent
        .where((call) => call.method == 'setSourceUrl')
        .map(
          (call) => ((call.arguments as Map)['url'] as String).split('/').last,
        );
    expect(started, ['bgm_home.mp3']);
    expect(sent.map((call) => call.method), contains('resume'));
  });

  // Another app in front, the screen off: until 24 Dec 2026 Android played on
  // then, and an iPhone, which stops the sound by itself, stayed silent
  // afterwards.
  group('the app is left', () {
    late _Settings settings;
    late ProviderContainer app;
    late SoundService sound;

    /// What the phone tells Flutter, which fills in the steps in between.
    Future<void> phoneReports(List<String> states) async {
      for (final state in states) {
        await messenger.handlePlatformMessage(
          'flutter/lifecycle',
          const StringCodec().encodeMessage('AppLifecycleState.$state'),
          (_) {},
        );
        await pumpEventQueue();
      }
    }

    Future<void> leave() => phoneReports(['inactive', 'paused']);
    Future<void> comeBack() => phoneReports(['inactive', 'resumed']);

    Future<void> openApp({
      TargetPlatform on = TargetPlatform.android,
      bool soundOn = true,
    }) async {
      debugDefaultTargetPlatformOverride = on;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await phoneReports(['resumed']);
      settings = _Settings()..values['sound'] = soundOn;
      app = ProviderContainer(
        overrides: [
          hiveStorageServiceProvider.overrideWithValue(settings),
          remoteConfigServiceProvider.overrideWithValue(_RemoteConfig()),
        ],
      );
      addTearDown(app.dispose);
      sound = app.read(soundServiceProvider);
    }

    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      test('${platform.name}: the music stops, and goes on after it', () async {
        await openApp(on: platform);
        await sound.playBgm('bgm_home.mp3');
        expect(playing(), {'bgm_home.mp3'});

        await leave();
        expect(playing(), isEmpty);
        sent.clear();

        await phoneReports(['inactive']);
        expect(
          playing(),
          isEmpty,
          reason: 'the lock screen can still be in front',
        );
        await phoneReports(['resumed']);
        expect(playing(), {'bgm_home.mp3'});
        expect(
          sent.map((call) => call.method),
          isNot(anyOf(contains('setSourceUrl'), contains('seek'))),
          reason: 'it goes on where it stopped, not from the start',
        );
      });
    }

    test('a look at the notifications does not stop it', () async {
      await openApp();
      await sound.playBgm('bgm_home.mp3');

      await phoneReports(['inactive']);
      expect(playing(), {'bgm_home.mp3'});
    });

    // An iPhone stops the music for a call without a word to the app, which
    // stays on the screen behind it.
    test('iPhone: after a call the music is started again', () async {
      await openApp(on: TargetPlatform.iOS);
      await sound.playBgm('bgm_home.mp3');
      await phoneReports(['inactive']);
      running.clear(); // the phone did that

      await phoneReports(['resumed']);
      expect(playing(), {'bgm_home.mp3'});
    });

    // Android stops the game's music when other music starts, and starts it
    // again itself after a call.
    test('Android: music started from the notifications stays', () async {
      await openApp(on: TargetPlatform.android);
      await sound.playBgm('bgm_home.mp3');
      await phoneReports(['inactive']);
      running.clear(); // the phone did that

      await phoneReports(['resumed']);
      expect(playing(), isEmpty);
    });

    // Every "go on" would add one more question per frame.
    test('the phone is not asked for the position all the time', () async {
      await openApp(on: TargetPlatform.iOS);
      await sound.playBgm('bgm_home.mp3');
      await leave();
      await comeBack();
      await phoneReports(['inactive', 'resumed']);

      expect(
        sent.map((call) => call.method),
        isNot(contains('getCurrentPosition')),
      );
    });

    test('music that is still loading waits until the app is back', () async {
      await openApp();
      await sound.playBgm('bgm_home.mp3');
      final battle = sound.playBgm('bgm_battle.mp3');
      await leave();
      await battle;
      expect(playing(), isEmpty);

      await comeBack();
      expect(playing(), {'bgm_battle.mp3'});
    });

    test('back while the music is still loading: only the new one', () async {
      await openApp();
      await sound.playBgm('bgm_home.mp3');
      await leave();
      await phoneReports(['inactive']);
      sent.clear();
      final battle = sound.playBgm('bgm_battle.mp3');
      await phoneReports(['resumed']);
      await battle;

      expect(playing(), {'bgm_battle.mp3'});
      final methods = sent.map((call) => call.method).toList();
      expect(
        methods.indexOf('resume'),
        greaterThan(methods.indexOf('setSourceUrl')),
        reason: 'not a moment of the old music',
      );
    });

    test('where there is no music, none starts', () async {
      await openApp();
      await sound.playBgm('bgm_home.mp3');
      await sound.stopBgm(); // like on the result of a battle

      await leave();
      await comeBack();
      expect(playing(), isEmpty);
    });

    test('the victory sound ends, and none starts out of sight', () async {
      await openApp();
      await sound.playVictory();
      expect(playing(), {'sfx_victory.wav'});

      await leave();
      expect(playing(), isEmpty);
      await sound.playVictory();
      expect(playing(), isEmpty);

      await comeBack();
      expect(playing(), isEmpty);
      await sound.playVictory();
      expect(playing(), {'sfx_victory.wav'});
    });

    // A player that runs without a sound would still stop the music of
    // another app, each time the player comes back to the game.
    test('with the sound switched off nothing plays', () async {
      await openApp(soundOn: false);
      await sound.playBgm('bgm_home.mp3');
      expect(playing(), isEmpty);
      await leave();
      await comeBack();
      expect(playing(), isEmpty);

      await sound.setEnabled(true);
      expect(playing(), {'bgm_home.mp3'});
      await sound.setEnabled(false);
      expect(playing(), isEmpty);
    });

    // An ad takes the phone's sound for itself. Until 24 Dec 2026 the music ran
    // on until then, and on Android it never came back: the phone had stopped it
    // for good, and an ad isn't leaving the app there.
    group('for an ad', () {
      late int adId;
      late Future<void> shown;

      bool iPhone() => defaultTargetPlatform == TargetPlatform.iOS;

      Future<void> adReports(String event) async {
        final channel = instanceManager.channel;
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(
            MethodCall('onAdEvent', {
              'adId': adId,
              'eventName': event,
              // ignore: invalid_use_of_protected_member
              'error': AdError(0, 'test', 'not now'),
            }),
          ),
          (_) {},
        );
        await pumpEventQueue();
      }

      Future<void> adOpens() => adReports(
        iPhone()
            ? 'adWillPresentFullScreenContent'
            : 'onAdShowedFullScreenContent',
      );
      Future<void> adCloses() => adReports(
        iPhone()
            ? 'adDidDismissFullScreenContent'
            : 'onAdDismissedFullScreenContent',
      );
      Future<void> adIsInFront() =>
          phoneReports(iPhone() ? ['inactive', 'paused'] : ['inactive']);

      /// The app with its music on, and an ad that is ready to be shown.
      Future<void> openAppWithAd({
        TargetPlatform on = TargetPlatform.android,
        bool rewarded = true,
        bool soundOn = true,
      }) async {
        messenger.setMockMethodCallHandler(instanceManager.channel, (
          call,
        ) async {
          if (call.method == 'MobileAds#initialize') {
            return InitializationStatus({});
          }
          if (call.method.startsWith('load')) {
            adId = (call.arguments as Map)['adId'] as int;
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(instanceManager.channel, null),
        );
        await openApp(on: on, soundOn: soundOn);
        await sound.playBgm('bgm_home.mp3');
        final ads = app.read(adServiceProvider);
        unawaited(rewarded ? ads.loadRewardedAd() : ads.loadInterstitialAd());
        await pumpEventQueue();
        await adReports('onAdLoaded');
        shown = rewarded ? ads.showRewardedAd() : ads.showInterstitialAd();
        await pumpEventQueue();
      }

      for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
        for (final rewarded in [true, false]) {
          final ad = rewarded ? 'rewarded' : 'interstitial';
          test('${platform.name}, $ad: the music pauses', () async {
            await openAppWithAd(on: platform, rewarded: rewarded);
            expect(playing(), {'bgm_home.mp3'});

            await adOpens();
            expect(playing(), isEmpty, reason: 'before the ad is heard');
            await adIsInFront();
            expect(playing(), isEmpty);

            sent.clear();
            await adCloses();
            await comeBack();
            await shown;
            expect(playing(), {'bgm_home.mp3'});
            expect(
              sent.map((call) => call.method),
              isNot(anyOf(contains('setSourceUrl'), contains('seek'))),
              reason: 'it goes on where it stopped, not from the start',
            );
          });

          test('${platform.name}, $ad: it cannot be shown', () async {
            await openAppWithAd(on: platform, rewarded: rewarded);
            await adReports(
              iPhone()
                  ? 'didFailToPresentFullScreenContentWithError'
                  : 'onFailedToShowFullScreenContent',
            );
            await shown;
            expect(playing(), {'bgm_home.mp3'});
          });
        }

        test('${platform.name}: the app is in front before the ad says it is '
            'closed', () async {
          await openAppWithAd(on: platform);
          await adOpens();
          await adIsInFront();

          await comeBack();
          await adCloses();
          expect(playing(), {'bgm_home.mp3'});
        });

        test('${platform.name}: left during the ad, and back to it', () async {
          await openAppWithAd(on: platform);
          await adOpens();
          await adIsInFront();
          await leave();
          // An iPhone can report this although the ad is still in front.
          await phoneReports(iPhone() ? ['inactive', 'resumed'] : ['inactive']);
          expect(playing(), isEmpty);

          await adCloses();
          await comeBack();
          expect(playing(), {'bgm_home.mp3'});
        });

        test('${platform.name}: the ad closes out of sight', () async {
          await openAppWithAd(on: platform);
          await adOpens();
          await adIsInFront();
          await leave();
          await adCloses();
          expect(playing(), isEmpty);

          await comeBack();
          expect(playing(), {'bgm_home.mp3'});
        });
      }

      test('a battle that is decided meanwhile makes no sound', () async {
        await openAppWithAd(rewarded: false);
        await adOpens();
        await sound.stopBgm(); // what the result screen does
        await sound.playVictory();
        expect(playing(), isEmpty);

        await adCloses();
        await comeBack();
        expect(playing(), isEmpty);
      });

      test('the victory sound ends when it opens', () async {
        await openAppWithAd();
        await sound.stopBgm();
        await sound.playVictory();
        expect(playing(), {'sfx_victory.wav'});

        await adOpens();
        expect(playing(), isEmpty);
      });

      test('with the sound switched off nothing starts after it', () async {
        await openAppWithAd(soundOn: false);
        await adOpens();
        await adCloses();
        await comeBack();
        expect(playing(), isEmpty);
      });
    });
  });
}

class _RemoteConfig implements RemoteConfigService {
  @override
  String getAdUnitId(String slot) => slot;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Settings extends HiveStorageService {
  final values = <String, Object?>{};

  @override
  dynamic getSetting(String key, {dynamic defaultValue}) =>
      values[key] ?? defaultValue;
}
