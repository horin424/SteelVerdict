// The battle type page offers only what the chosen world has a scenario for.
// Until 25 Dec 2026 the cards 「ボスバトル」 and 「歴史パズル」 of the naval world
// and 「歴史パズル」 of 「最後の日」 led to an empty page. A card comes back by
// itself when an admin adds a scenario.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/app.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/scenario_selection/widgets/scenario_card.dart';
import 'package:strategy_game/features/world_setting/world_setting_providers.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'whole_app.dart';

/// The worlds players see and what they have scenarios for, as on the live
/// server on 25 Dec 2026.
const _live = {
  '1830_fantasy': ['standard', 'boss', 'history'],
  'aces_high': ['standard', 'boss', 'history'],
  'last_breath': ['standard', 'boss'],
  '1830_naval': ['standard'],
};

GameConfigModel _game(Map<String, List<String>> worlds) =>
    GameConfigModel.fromJson({
      'worldviews': {
        for (final world in worlds.keys)
          world: {
            'title': world,
            'titleJa': world,
            'stats': ['strength', 'intellect', 'skill', 'life'],
          },
      },
      'scenarios': {
        for (final MapEntry(key: world, value: types) in worlds.entries)
          for (final type in types)
            '${world}_$type': {
              'title': '$world $type',
              'worldviewKey': world,
              'battleType': type,
              'difficulty': 1,
              // Locked ones count: the player can see and unlock them.
              'isFree': false,
              'isUnlocked': false,
            },
      },
    });

void main() {
  final l10n = lookupAppLocalizations(const Locale('ja'));
  final titles = {
    'standard': l10n.battleTypeStandard,
    'boss': l10n.battleTypeBoss,
    'history': l10n.battleTypeHistory,
  };
  const path = [RouteNames.home, RouteNames.battleType];

  /// The cards on the page, from the top.
  List<String> cards(WidgetTester tester) {
    final seen = {
      for (final MapEntry(key: type, value: title) in titles.entries)
        if (find.text(title).evaluate().isNotEmpty)
          type: tester.getTopLeft(find.text(title)).dy,
    };
    return seen.keys.toList()..sort((a, b) => seen[a]!.compareTo(seen[b]!));
  }

  for (final MapEntry(key: world, value: types) in _live.entries) {
    testWidgets('$world: $types', (tester) async {
      await openApp(tester, path, world: world, config: _game(_live));
      expect(cards(tester), types);
      // None of them leads to an empty page.
      for (final type in types) {
        await tester.tap(find.text(titles[type]!));
        await settle(tester);
        expect(find.byType(ScenarioCard), findsOneWidget, reason: type);
        expect(find.text(l10n.scenarioNoAvailable), findsNothing);
        Navigator.pop(tester.element(find.byType(ScenarioCard)));
        await settle(tester);
      }
      await closeApp(tester);
    });
  }

  testWidgets('another world is chosen: its own cards', (tester) async {
    await openApp(tester, path, world: '1830_naval', config: _game(_live));
    expect(cards(tester), ['standard']);
    final app = ProviderScope.containerOf(tester.element(find.byType(App)));
    await app
        .read(selectedWorldviewKeyProvider.notifier)
        .select('1830_fantasy');
    await settle(tester);
    expect(cards(tester), ['standard', 'boss', 'history']);
    await closeApp(tester);
  });

  testWidgets('a scenario is added on the server: the card appears', (
    tester,
  ) async {
    final server = StreamController<GameConfigModel>();
    await openApp(
      tester,
      path,
      world: '1830_naval',
      more: [gameConfigSourceProvider.overrideWithValue(() => server.stream)],
    );
    // Not known yet what there is: nothing is hidden.
    expect(cards(tester), ['standard', 'boss', 'history']);
    server.add(_game(_live));
    await settle(tester);
    expect(cards(tester), ['standard']);
    server.add(
      _game({
        ..._live,
        '1830_naval': ['standard', 'boss'],
      }),
    );
    await settle(tester);
    expect(cards(tester), ['standard', 'boss']);
    await closeApp(tester);
    unawaited(server.close());
  });

  testWidgets('the settings of the server are not there yet: every card', (
    tester,
  ) async {
    final server = StreamController<GameConfigModel>();
    // The app's own settings have only standard scenarios for this world.
    await openApp(
      tester,
      path,
      world: '1830_fantasy',
      more: [gameConfigSourceProvider.overrideWithValue(() => server.stream)],
    );
    expect(cards(tester), ['standard', 'boss', 'history']);
    await closeApp(tester);
    unawaited(server.close());
  });

  testWidgets('no scenario at all: every card, never an empty page', (
    tester,
  ) async {
    await openApp(
      tester,
      path,
      world: '2150_scifi',
      config: _game({'2150_scifi': [], 'aces_high': []}),
    );
    expect(cards(tester), ['standard', 'boss', 'history']);
    await closeApp(tester);
  });
}
