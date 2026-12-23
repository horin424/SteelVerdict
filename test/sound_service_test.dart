// What SoundService sends to the phone. The player plugin's messages end here
// instead of on a phone, and the sound files are the app's own.
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/services/sound/sound_service.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final sent = <MethodCall>[];
  final events = <String, MockStreamHandlerEventSink>{};
  late Directory cache;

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
        if (call.method == 'setSourceUrl') {
          events[id]!.success({'event': 'audio.onPrepared', 'value': true});
        }
        return null;
      },
    );
  });
  tearDownAll(() => cache.deleteSync(recursive: true));

  Future<List<String>> startSoundOn(TargetPlatform platform) async {
    sent.clear();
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
}
