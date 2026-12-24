class RemoteConfigKeys {
  RemoteConfigKeys._();

  static const String rcWorldviews = 'worldviews';
  static const String rcScenarios = 'scenarios';
  static const String rcModeAddons = 'mode_addons';
  static const String rcTicketCosts = 'ticket_costs';
  static const String rcAdUnitRewarded = 'ad_unit_rewarded';
  static const String rcAdUnitInterstitial = 'ad_unit_interstitial';
  // iOS: AdMob's iOS app has its own ad units; the two keys above are Android's.
  static const String rcAdUnitRewardedIos = 'ad_unit_rewarded_ios';
  static const String rcAdUnitInterstitialIos = 'ad_unit_interstitial_ios';
  static const String rcMaintenanceMode = 'maintenance_mode';
  static const String rcMinAppVersion = 'min_app_version';
  static const String rcFeatureFlags = 'feature_flags';
}
