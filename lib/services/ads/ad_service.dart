typedef RewardCallback = void Function(int amount, String type);

abstract class AdService {
  /// Load a rewarded ad.
  Future<void> loadRewardedAd();

  /// Show the loaded rewarded ad. Returns true if reward was granted.
  ///
  /// With [serverUserId], Google also tells the server about the reward
  /// (AdMob server-side verification, admobRewardCallback), with that uid
  /// and [serverCustomData]. The ad tickets come only that way.
  Future<bool> showRewardedAd({
    RewardCallback? onRewarded,
    String? serverUserId,
    String? serverCustomData,
  });

  /// Ask for an interstitial ad ahead of time: it needs some seconds to come.
  /// One that is ready or on its way is not asked for again.
  Future<void> loadInterstitialAd();

  /// Show an interstitial ad. If it isn't there yet, the player waits for it,
  /// but not for long. Nothing is shown if [stillWanted] says no by then, or if
  /// the player has left the app.
  Future<void> showInterstitialAd({bool Function()? stillWanted});

  /// Whether a rewarded ad is loaded and ready.
  bool get isRewardedAdLoaded;

  /// Whether an interstitial ad is loaded and ready.
  bool get isInterstitialAdLoaded;

  /// Dispose of all ads.
  void dispose();
}
