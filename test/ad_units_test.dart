import 'dart:async';
import 'dart:io';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// ignore: implementation_imports
import 'package:google_mobile_ads/src/ad_instance_manager.dart'
    show instanceManager;
import 'package:strategy_game/core/constants/remote_config_keys.dart';
import 'package:strategy_game/services/ads/admob_ad_service.dart';
import 'package:strategy_game/services/remote_config/firebase_remote_config_service.dart';
import 'package:strategy_game/services/sound/sound_service.dart';

/// Which ad units the app uses, also after a start in which Remote Config
/// could not be read. Google's test units must never be among them: their ads
/// bring the player no tickets and the developer no income.
void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  // The IDs themselves stay out of the test's output.
  bool googleTest(String id) => id.contains('3940256099942544');
  bool own(String id) => id.startsWith('ca-app-pub-') && !googleTest(id);

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    final phone = platform == TargetPlatform.iOS ? 'iPhone' : 'Android';
    final rewardedKey = platform == TargetPlatform.iOS
        ? RemoteConfigKeys.rcAdUnitRewardedIos
        : RemoteConfigKeys.rcAdUnitRewarded;
    final interstitialKey = platform == TargetPlatform.iOS
        ? RemoteConfigKeys.rcAdUnitInterstitialIos
        : RemoteConfigKeys.rcAdUnitInterstitial;

    group(phone, () {
      setUp(() => debugDefaultTargetPlatformOverride = platform);

      test('after a good start: the units of Remote Config', () async {
        final remote = _Remote(
          online: {rewardedKey: 'rewarded-1', interstitialKey: 'between-1'},
        );
        final service = FirebaseRemoteConfigService(remoteConfig: remote);
        await service.fetchAndActivate();
        expect(service.getAdUnitId('rewarded'), 'rewarded-1');
        expect(service.getAdUnitId('interstitial'), 'between-1');
      });

      test(
        'first start ever, without a connection: the app\'s own units',
        () async {
          final service = FirebaseRemoteConfigService(remoteConfig: _Remote());
          await service.fetchAndActivate();
          final rewarded = service.getAdUnitId('rewarded');
          final interstitial = service.getAdUnitId('interstitial');
          expect(own(rewarded), isTrue);
          expect(own(interstitial), isTrue);
          expect(rewarded == interstitial, isFalse);
        },
      );

      test(
        'a later start without a connection: the units of the last good one',
        () async {
          final remote = _Remote(
            lastGoodStart: {
              rewardedKey: 'rewarded-1',
              interstitialKey: 'between-1',
            },
          );
          final service = FirebaseRemoteConfigService(remoteConfig: remote);
          await service.fetchAndActivate();
          expect(service.getAdUnitId('rewarded'), 'rewarded-1');
          expect(service.getAdUnitId('interstitial'), 'between-1');
        },
      );

      test('a fetch that never ends, as on a new simulator', () async {
        final remote = _Remote(standsStill: true);
        final service = FirebaseRemoteConfigService(remoteConfig: remote);
        unawaited(service.fetchAndActivate());
        await pumpEventQueue();
        expect(remote.asked, isTrue);
        expect(own(service.getAdUnitId('rewarded')), isTrue);
        expect(own(service.getAdUnitId('interstitial')), isTrue);
      });

      test('before Remote Config has said anything at all', () {
        final service = FirebaseRemoteConfigService(remoteConfig: _Remote());
        expect(own(service.getAdUnitId('rewarded')), isTrue);
        expect(own(service.getAdUnitId('interstitial')), isTrue);
      });

      test('a Remote Config that only throws', () {
        final service = FirebaseRemoteConfigService(
          remoteConfig: _Remote(throws: true),
        );
        expect(own(service.getAdUnitId('rewarded')), isTrue);
        expect(own(service.getAdUnitId('interstitial')), isTrue);
      });

      test('a unit left empty in Remote Config', () async {
        final remote = _Remote(online: {rewardedKey: '', interstitialKey: ''});
        final service = FirebaseRemoteConfigService(remoteConfig: remote);
        await service.fetchAndActivate();
        expect(own(service.getAdUnitId('rewarded')), isTrue);
        expect(own(service.getAdUnitId('interstitial')), isTrue);
      });

      test('other settings that cannot be read leave the ads alone', () async {
        final remote = _Remote(
          online: {
            rewardedKey: 'rewarded-1',
            RemoteConfigKeys.rcWorldviews: '{"broken',
          },
        );
        final service = FirebaseRemoteConfigService(remoteConfig: remote);
        await service.fetchAndActivate();
        expect(service.getAdUnitId('rewarded'), 'rewarded-1');
        expect(own(service.getAdUnitId('interstitial')), isTrue);
      });

      test('what the app asks Google for after such a start', () async {
        TestWidgetsFlutterBinding.ensureInitialized();
        final google =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final asked = <String, String>{};
        google.setMockMethodCallHandler(instanceManager.channel, (call) async {
          if (call.method == 'MobileAds#initialize') {
            return InitializationStatus({});
          }
          if (call.method.startsWith('load')) {
            asked[call.method] = (call.arguments as Map)['adUnitId'] as String;
            throw PlatformException(code: 'no ad in a test');
          }
          return null;
        });
        addTearDown(
          () => google.setMockMethodCallHandler(instanceManager.channel, null),
        );

        final service = FirebaseRemoteConfigService(remoteConfig: _Remote());
        await service.fetchAndActivate();
        final ads = AdMobAdService(
          remoteConfigService: service,
          soundService: _NoSound(),
        );
        await ads.loadRewardedAd();
        await ads.loadInterstitialAd();
        final rewarded = asked['loadRewardedAd']!;
        final interstitial = asked['loadInterstitialAd']!;
        expect(own(rewarded), isTrue);
        expect(own(interstitial), isTrue);
        expect(rewarded == interstitial, isFalse);
      });

      test('the server gives tickets for the built-in rewarded unit', () {
        final service = FirebaseRemoteConfigService(remoteConfig: _Remote());
        final server = File(
          'functions/src/tickets/adReward.ts',
        ).readAsStringSync();
        final list = RegExp(
          r'REWARDED_AD_UNITS[^\[]*\[\] = \[(.*?)\];',
          dotAll: true,
        ).firstMatch(server)!.group(1)!;
        final unit = service.getAdUnitId('rewarded');
        expect(list.contains('"$unit"'), isTrue);
        expect(list.contains(service.getAdUnitId('interstitial')), isFalse);
      });
    });
  }

  test('iPhone and Android have units of their own', () {
    final service = FirebaseRemoteConfigService(remoteConfig: _Remote());
    final units = <String>{};
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      debugDefaultTargetPlatformOverride = platform;
      units
        ..add(service.getAdUnitId('rewarded'))
        ..add(service.getAdUnitId('interstitial'));
    }
    expect(units.length, 4);
  });
}

class _NoSound implements SoundService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Remote Config as the app sees it: a value comes from the last fetch that
/// was activated, else from the defaults, else it is empty.
class _Remote implements FirebaseRemoteConfig {
  _Remote({
    this.online,
    Map<String, String> lastGoodStart = const {},
    this.standsStill = false,
    this.throws = false,
  }) : _active = {...lastGoodStart};

  /// What Google's server answers; null = no connection.
  final Map<String, String>? online;
  final bool standsStill;
  final bool throws;
  bool asked = false;

  Map<String, String> _active;
  Map<String, dynamic> _defaults = {};

  @override
  Future<void> setConfigSettings(RemoteConfigSettings settings) async {}

  @override
  Future<void> setDefaults(Map<String, dynamic> defaultParameters) async =>
      _defaults = defaultParameters;

  @override
  Future<bool> fetchAndActivate() async {
    asked = true;
    if (standsStill) return Completer<bool>().future;
    if (online == null) throw Exception('no connection');
    _active = {...online!};
    return true;
  }

  @override
  String getString(String key) {
    if (throws) throw StateError('nothing read yet');
    return '${_active[key] ?? _defaults[key] ?? ''}';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
