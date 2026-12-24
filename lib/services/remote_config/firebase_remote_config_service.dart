import 'dart:convert';
import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import '../../models/game_config_model.dart';
import '../../core/constants/remote_config_keys.dart';
import 'remote_config_service.dart';

/// The app's own ad units, used as long as Remote Config names no others. Not
/// Google's test units: their ads bring the player no tickets and the developer
/// no income. AdMob has one app per platform, each with its own units.
const _builtInAdUnits = {
  RemoteConfigKeys.rcAdUnitRewarded: 'ca-app-pub-1628452493399507/9303443517',
  RemoteConfigKeys.rcAdUnitInterstitial: 'ca-app-pub-1628452493399507/8704677710',
  RemoteConfigKeys.rcAdUnitRewardedIos: 'ca-app-pub-1628452493399507/4573861010',
  RemoteConfigKeys.rcAdUnitInterstitialIos: 'ca-app-pub-1628452493399507/9526938246',
};

class FirebaseRemoteConfigService implements RemoteConfigService {
  final FirebaseRemoteConfig _remoteConfig;
  GameConfigModel _cachedConfig = GameConfigModel.defaults();

  FirebaseRemoteConfigService({FirebaseRemoteConfig? remoteConfig})
      : _remoteConfig = remoteConfig ?? FirebaseRemoteConfig.instance;

  @override
  Future<void> fetchAndActivate() async {
    try {
      await _remoteConfig.setConfigSettings(RemoteConfigSettings(
        fetchTimeout: const Duration(seconds: 10),
        minimumFetchInterval: const Duration(hours: 1),
      ));

      // Set default values
      await _remoteConfig.setDefaults({
        RemoteConfigKeys.rcWorldviews: '{}',
        RemoteConfigKeys.rcScenarios: '{}',
        RemoteConfigKeys.rcModeAddons: '{}',
        RemoteConfigKeys.rcTicketCosts: '{"normal":1,"tabletop":2,"epic":3,"boss":5,"practice":0,"pvp":1,"claude":3}',
        ..._builtInAdUnits,
        RemoteConfigKeys.rcMaintenanceMode: false,
        RemoteConfigKeys.rcMinAppVersion: '',
      });

      await _remoteConfig.fetchAndActivate();
      _parseAndCacheConfig();
    } catch (e) {
      debugPrint('RemoteConfig.fetchAndActivate error: $e');
      // Keep using defaults
    }
  }

  void _parseAndCacheConfig() {
    try {
      final worldviewsJson = _remoteConfig.getString(RemoteConfigKeys.rcWorldviews);
      final scenariosJson = _remoteConfig.getString(RemoteConfigKeys.rcScenarios);
      final modeAddonsJson = _remoteConfig.getString(RemoteConfigKeys.rcModeAddons);
      final ticketCostsJson = _remoteConfig.getString(RemoteConfigKeys.rcTicketCosts);

      final configMap = <String, dynamic>{
        'adUnitRewarded': getAdUnitId('rewarded'),
        'adUnitInterstitial': getAdUnitId('interstitial'),
      };

      if (worldviewsJson.isNotEmpty && worldviewsJson != '{}') {
        configMap['worldviews'] = jsonDecode(worldviewsJson);
      }
      if (scenariosJson.isNotEmpty && scenariosJson != '{}') {
        configMap['scenarios'] = jsonDecode(scenariosJson);
      }
      if (modeAddonsJson.isNotEmpty && modeAddonsJson != '{}') {
        configMap['modeAddons'] = jsonDecode(modeAddonsJson);
      }
      if (ticketCostsJson.isNotEmpty) {
        configMap['ticketCosts'] = jsonDecode(ticketCostsJson);
      }

      _cachedConfig = GameConfigModel.fromJson(configMap);
    } catch (e) {
      debugPrint('RemoteConfig parse error: $e');
      _cachedConfig = GameConfigModel.defaults();
    }
  }

  @override
  GameConfigModel getGameConfig() => _cachedConfig;

  @override
  String getAdUnitId(String slot) {
    final ios = defaultTargetPlatform == TargetPlatform.iOS;
    final String key;
    switch (slot) {
      case 'rewarded':
        key = ios ? RemoteConfigKeys.rcAdUnitRewardedIos : RemoteConfigKeys.rcAdUnitRewarded;
      case 'interstitial':
        key = ios ? RemoteConfigKeys.rcAdUnitInterstitialIos : RemoteConfigKeys.rcAdUnitInterstitial;
      default:
        return '';
    }
    // Asked for each ad, not once at the start: after a start without a
    // connection these are the units of the last good one.
    try {
      final unit = _remoteConfig.getString(key);
      if (unit.isNotEmpty) return unit;
    } catch (e) {
      debugPrint('RemoteConfig ad unit error: $e');
    }
    return _builtInAdUnits[key]!;
  }

  @override
  int getTicketCost(String gameMode) {
    return _cachedConfig.ticketCosts[gameMode] ?? 1;
  }

  @override
  bool get isMaintenanceMode {
    try {
      return _remoteConfig.getBool(RemoteConfigKeys.rcMaintenanceMode);
    } catch (e) {
      return false;
    }
  }

  @override
  String get minAppVersion {
    try {
      return _remoteConfig.getString(RemoteConfigKeys.rcMinAppVersion).trim();
    } catch (e) {
      return '';
    }
  }
}
