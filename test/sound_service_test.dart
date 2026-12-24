// What SoundService sends to the phone. The player plugin's messages end here
// instead of on a phone, and the sound files are the app's own.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';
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

  // Another app in front, the screen off, a full-screen ad: until 24 Dec 2026
  // Android played on then, and an iPhone, which stops the sound by itself,
  // stayed silent afterwards.
  group('the app is left', () {
    late _Settings settings;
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
      final container = ProviderContainer(
        overrides: [hiveStorageServiceProvider.overrideWithValue(settings)],
      );
      addTearDown(container.dispose);
      sound = container.read(soundServiceProvider);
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
  });
}

class _Settings extends HiveStorageService {
  final values = <String, Object?>{};

  @override
  dynamic getSetting(String key, {dynamic defaultValue}) =>
      values[key] ?? defaultValue;
}
