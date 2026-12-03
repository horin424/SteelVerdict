import '../../core/constants/app_constants.dart';
import '../../models/game_config_model.dart';
import '../../models/worldview_model.dart';

/// The worlds the app shows to players: those with at least one scenario.
///
/// Version 1 hides worlds that cannot be played yet. The client chose to hide
/// 戦国時代 and 宇宙征服 (3 Dec 2026), which have no scenarios; 最後の日 shows
/// once its scenarios are added. A world appears by itself as soon as an admin
/// adds a scenario to it, with no app update. The admin screens still list
/// every world in the config.
///
/// If no world has a scenario (an empty or broken config), every world is
/// returned, so the player is never left with nothing to pick.
Map<String, WorldviewModel> playableWorldviews(GameConfigModel config) {
  final worldsWithScenarios = {
    for (final s in config.scenarios.values) s.worldviewKey,
  };
  final playable = <String, WorldviewModel>{
    for (final e in config.worldviews.entries)
      if (worldsWithScenarios.contains(e.key)) e.key: e.value,
  };
  return playable.isEmpty ? config.worldviews : playable;
}

/// Where the selection should move when the selected world is not shown: a
/// world picked before version 1 hid it, or one that lost its scenarios.
///
/// Returns null when the selection can stay. Prefers the default world.
String? worldviewFallbackKey(
  Map<String, WorldviewModel> shown,
  String selected,
) {
  if (shown.isEmpty || shown.containsKey(selected)) return null;
  return shown.containsKey(AppConstants.defaultWorldviewKey)
      ? AppConstants.defaultWorldviewKey
      : shown.keys.first;
}
