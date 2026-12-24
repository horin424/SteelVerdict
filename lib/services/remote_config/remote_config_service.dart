import '../../models/game_config_model.dart';

abstract class RemoteConfigService {
  /// Fetch and activate the latest Remote Config values.
  Future<void> fetchAndActivate();

  /// Get the full game config from Remote Config.
  GameConfigModel getGameConfig();

  /// Get this platform's ad unit ID for the given slot ('rewarded' or
  /// 'interstitial'). Never empty, also when Remote Config cannot be read.
  String getAdUnitId(String slot);

  /// Get the ticket cost for a specific game mode.
  int getTicketCost(String gameMode);

  /// Check if maintenance mode is enabled.
  bool get isMaintenanceMode;

  /// The lowest app version that may still be used ('' = no minimum).
  String get minAppVersion;
}
