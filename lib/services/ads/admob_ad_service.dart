import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../remote_config/remote_config_service.dart';
import '../sound/sound_service.dart';
import 'ad_service.dart';

class AdMobAdService implements AdService {
  /// The longest wait for an interstitial ad the player has chosen to watch.
  static const _longestWait = Duration(seconds: 8);

  /// Google: "ads expire after an hour"
  /// (https://developers.google.com/admob/android/interstitial).
  static const _adLifetime = Duration(hours: 1);

  final RemoteConfigService _remoteConfigService;
  final SoundService _soundService;
  final DateTime Function() _now;

  RewardedAd? _rewardedAd;
  InterstitialAd? _interstitialAd;
  late DateTime _interstitialLoadedAt;
  Future<void>? _interstitialRequest;
  bool _isRewardedLoaded = false;

  AdMobAdService({
    required RemoteConfigService remoteConfigService,
    required SoundService soundService,
    DateTime Function() now = DateTime.now,
  })  : _remoteConfigService = remoteConfigService,
        _soundService = soundService,
        _now = now {
    MobileAds.instance.initialize();
  }

  String get _rewardedAdUnitId => _remoteConfigService.getAdUnitId('rewarded');

  String get _interstitialAdUnitId => _remoteConfigService.getAdUnitId('interstitial');

  @override
  Future<void> loadRewardedAd() async {
    if (_isRewardedLoaded) return; // Already loaded
    final completer = _AsyncCompleter<void>();
    try {
      await RewardedAd.load(
        adUnitId: _rewardedAdUnitId,
        request: const AdRequest(),
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            _rewardedAd = ad;
            _isRewardedLoaded = true;
            debugPrint('Rewarded ad loaded');
            completer.complete(null);
          },
          onAdFailedToLoad: (error) {
            _isRewardedLoaded = false;
            debugPrint('Rewarded ad failed to load: $error');
            completer.complete(null);
          },
        ),
      );
      await completer.future;
    } catch (e) {
      debugPrint('loadRewardedAd error: $e');
    }
  }

  @override
  Future<bool> showRewardedAd({
    RewardCallback? onRewarded,
    String? serverUserId,
    String? serverCustomData,
  }) async {
    if (_rewardedAd == null || !_isRewardedLoaded) {
      debugPrint('Rewarded ad not loaded');
      await loadRewardedAd();
      return false;
    }

    bool rewarded = false;
    final completer = _AsyncCompleter<bool>();

    _rewardedAd!.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _soundService.adOpened(),
      onAdDismissedFullScreenContent: (ad) {
        _soundService.adClosed();
        ad.dispose();
        _rewardedAd = null;
        _isRewardedLoaded = false;
        completer.complete(rewarded);
        loadRewardedAd(); // Pre-load next
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        _rewardedAd = null;
        _isRewardedLoaded = false;
        completer.complete(false);
        loadRewardedAd();
      },
    );

    try {
      if (serverUserId != null) {
        // Set after loading and before showing, as AdMob asks.
        await _rewardedAd!.setServerSideOptions(ServerSideVerificationOptions(
          userId: serverUserId,
          customData: serverCustomData,
        ));
      }
      await _rewardedAd!.show(
        onUserEarnedReward: (ad, reward) {
          rewarded = true;
          onRewarded?.call(reward.amount.toInt(), reward.type);
        },
      );
      return completer.future;
    } catch (e) {
      debugPrint('showRewardedAd error: $e');
      return false;
    }
  }

  @override
  Future<void> loadInterstitialAd() async {
    final ad = _interstitialAd;
    if (ad != null) {
      if (_now().difference(_interstitialLoadedAt) < _adLifetime) return;
      _interstitialAd = null;
      ad.dispose();
    }
    await (_interstitialRequest ??= _requestInterstitialAd()
        .whenComplete(() => _interstitialRequest = null));
  }

  /// Ends with Google's answer.
  Future<void> _requestInterstitialAd() async {
    final answer = Completer<void>();
    try {
      await InterstitialAd.load(
        adUnitId: _interstitialAdUnitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _interstitialAd?.dispose(); // This one took more than a minute.
            _interstitialAd = ad;
            _interstitialLoadedAt = _now();
            debugPrint('Interstitial ad loaded');
            answer.complete();
          },
          onAdFailedToLoad: (error) {
            debugPrint('Interstitial ad failed to load: $error');
            answer.complete();
          },
        ),
      );
      // Without an answer the next try asks anew.
      await answer.future.timeout(const Duration(minutes: 1));
    } catch (e) {
      debugPrint('loadInterstitialAd error: $e');
    }
  }

  /// The player is in another app, or the screen is off.
  bool get _appIsLeft {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused;
  }

  @override
  Future<void> showInterstitialAd({bool Function()? stillWanted}) async {
    await loadInterstitialAd().timeout(
      _longestWait,
      onTimeout: () => debugPrint('Interstitial ad takes too long'),
    );
    final ad = _interstitialAd;
    if (ad == null) {
      debugPrint('Interstitial ad not loaded');
      return;
    }
    // Too late for this time. The ad is kept for the next.
    if (_appIsLeft || !(stillWanted?.call() ?? true)) return;

    _interstitialAd = null; // It can be shown only once.
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _soundService.adOpened(),
      onAdDismissedFullScreenContent: (ad) {
        _soundService.adClosed();
        ad.dispose();
        loadInterstitialAd(); // Pre-load next
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        loadInterstitialAd();
      },
    );

    try {
      await ad.show();
    } catch (e) {
      debugPrint('showInterstitialAd error: $e');
    }
  }

  @override
  bool get isRewardedAdLoaded => _isRewardedLoaded;

  @override
  bool get isInterstitialAdLoaded => _interstitialAd != null;

  @override
  void dispose() {
    _rewardedAd?.dispose();
    _interstitialAd?.dispose();
  }
}

/// Simple async completer helper to avoid importing dart:async directly.
class _AsyncCompleter<T> {
  T? _value;
  bool _isCompleted = false;
  final List<void Function(T)> _listeners = [];

  void complete(T value) {
    _value = value;
    _isCompleted = true;
    for (final l in _listeners) {
      l(value);
    }
  }

  Future<T> get future async {
    if (_isCompleted) return _value as T;
    // Simple polling approach
    while (!_isCompleted) {
      await Future.delayed(const Duration(milliseconds: 100));
    }
    return _value as T;
  }
}
