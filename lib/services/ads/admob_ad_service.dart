import 'package:flutter/foundation.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../remote_config/remote_config_service.dart';
import '../sound/sound_service.dart';
import 'ad_service.dart';

class AdMobAdService implements AdService {
  final RemoteConfigService _remoteConfigService;
  final SoundService _soundService;

  RewardedAd? _rewardedAd;
  InterstitialAd? _interstitialAd;
  bool _isRewardedLoaded = false;
  bool _isInterstitialLoaded = false;

  AdMobAdService({
    required RemoteConfigService remoteConfigService,
    required SoundService soundService,
  })  : _remoteConfigService = remoteConfigService,
        _soundService = soundService {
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
    try {
      await InterstitialAd.load(
        adUnitId: _interstitialAdUnitId,
        request: const AdRequest(),
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            _interstitialAd = ad;
            _isInterstitialLoaded = true;
            debugPrint('Interstitial ad loaded');
          },
          onAdFailedToLoad: (error) {
            _isInterstitialLoaded = false;
            debugPrint('Interstitial ad failed to load: $error');
          },
        ),
      );
    } catch (e) {
      debugPrint('loadInterstitialAd error: $e');
    }
  }

  @override
  Future<void> showInterstitialAd() async {
    if (_interstitialAd == null || !_isInterstitialLoaded) {
      debugPrint('Interstitial ad not loaded');
      return;
    }

    _interstitialAd!.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _soundService.adOpened(),
      onAdDismissedFullScreenContent: (ad) {
        _soundService.adClosed();
        ad.dispose();
        _interstitialAd = null;
        _isInterstitialLoaded = false;
        loadInterstitialAd(); // Pre-load next
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        _interstitialAd = null;
        _isInterstitialLoaded = false;
        loadInterstitialAd();
      },
    );

    try {
      await _interstitialAd!.show();
    } catch (e) {
      debugPrint('showInterstitialAd error: $e');
    }
  }

  @override
  bool get isRewardedAdLoaded => _isRewardedLoaded;

  @override
  bool get isInterstitialAdLoaded => _isInterstitialLoaded;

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
