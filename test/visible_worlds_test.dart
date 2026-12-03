// Version 1 shows only worlds with at least one scenario. The client hides
// 戦国時代 and 宇宙征服 (no scenarios yet); 最後の日 appears once its scenarios
// are added (3 Dec 2026). A hidden world comes back by itself when an admin
// adds a scenario to it.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/game_mode_selection/game_mode_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/features/world_setting/screens/world_setting_selection_screen.dart';
import 'package:strategy_game/features/world_setting/visible_worlds.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';

/// Settings in memory instead of Hive.
class _Storage extends HiveStorageService {
  final Map<String, dynamic> settings;
  _Storage(this.settings);

  @override
  dynamic getSetting(String key, {dynamic defaultValue}) => settings[key] ?? defaultValue;

  @override
  Future<void> saveSetting(String key, dynamic value) async => settings[key] = value;
}

const _stats = ['strength', 'wisdom', 'technology', 'artistry'];

Map<String, dynamic> _world(String title, String titleJa) => {
      'title': title,
      'titleJa': titleJa,
      'stats': _stats,
    };

Map<String, dynamic> _scenario(String world, {bool locked = false}) => {
      'title': 'S',
      'worldviewKey': world,
      'difficulty': 1,
      'isFree': !locked,
      'isUnlocked': !locked,
    };

/// The six live worlds (3 Dec 2026), in config order. Only three have scenarios.
Map<String, dynamic> _liveLike({Map<String, dynamic> extraScenarios = const {}}) => {
      'worldviews': {
        'last_breath': _world('Last Breath', '最後の日'),
        'feudal_japan': _world('Feudal Japan', '戦国時代'),
        '1830_fantasy': _world('1830 Fantasy', 'ファンタジー戦争'),
        'aces_high': _world('Aces High', '制空戦'),
        '2150_scifi': _world('2150 Sci-Fi', '宇宙征服'),
        '1830_naval': _world('1830 Naval', '海戦'),
      },
      'scenarios': {
        'f1': _scenario('1830_fantasy'),
        'f2': _scenario('1830_fantasy', locked: true),
        'a1': _scenario('aces_high'),
        'n1': _scenario('1830_naval'),
        ...extraScenarios,
      },
    };

void main() {
  group('which worlds are shown', () {
    test('only worlds with a scenario, in config order', () {
      final config = GameConfigModel.fromJson(_liveLike());
      expect(playableWorldviews(config).keys, ['1830_fantasy', 'aces_high', '1830_naval']);
      // The admin screens still see all six.
      expect(config.worldviews.length, 6);
    });

    test('最後の日 appears as soon as it has a scenario', () {
      final config = GameConfigModel.fromJson(
        _liveLike(extraScenarios: {'last_001': _scenario('last_breath')}),
      );
      expect(playableWorldviews(config).keys,
          ['last_breath', '1830_fantasy', 'aces_high', '1830_naval']);
    });

    test('a world whose only scenarios are locked is still shown', () {
      final config = GameConfigModel.fromJson(
        _liveLike(extraScenarios: {'k1': _scenario('2150_scifi', locked: true)}),
      );
      expect(playableWorldviews(config).containsKey('2150_scifi'), isTrue);
    });

    test('no world has a scenario: every world is shown, never none', () {
      final config = GameConfigModel.fromJson({
        'worldviews': {
          'w_a': _world('A', 'A'),
          'w_b': _world('B', 'B'),
        },
        'scenarios': {'x': _scenario('somewhere_else')},
      });
      expect(playableWorldviews(config).keys, ['w_a', 'w_b']);
    });
  });

  group('moving the selection off a hidden world', () {
    final shown = playableWorldviews(GameConfigModel.fromJson(_liveLike()));

    test('a shown world stays selected', () {
      expect(worldviewFallbackKey(shown, 'aces_high'), isNull);
    });

    test('a hidden world moves to the default world', () {
      expect(worldviewFallbackKey(shown, 'feudal_japan'), '1830_fantasy');
      expect(worldviewFallbackKey(shown, 'unknown_world'), '1830_fantasy');
    });

    test('without the default world it moves to the first shown one', () {
      final noDefault = Map.of(shown)..remove('1830_fantasy');
      expect(worldviewFallbackKey(noDefault, '2150_scifi'), 'aces_high');
    });

    test('nothing shown: no move', () {
      expect(worldviewFallbackKey(const {}, 'feudal_japan'), isNull);
    });
  });

  group('the providers', () {
    ProviderContainer container({required bool loaded, required String selected}) {
      final c = ProviderContainer(overrides: [
        gameConfigProvider.overrideWithValue(GameConfigModel.fromJson(_liveLike())),
        gameConfigLoadedProvider.overrideWithValue(loaded),
        hiveStorageServiceProvider.overrideWithValue(_Storage({'selected_worldview': selected})),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('the world lists get only the shown worlds', () {
      final c = container(loaded: true, selected: 'aces_high');
      expect(c.read(availableWorldviewsProvider).keys, ['1830_fantasy', 'aces_high', '1830_naval']);
    });

    test('a hidden selection is moved only after the real config has arrived', () {
      expect(container(loaded: false, selected: 'feudal_japan').read(worldviewFallbackKeyProvider), isNull);
      expect(container(loaded: true, selected: 'feudal_japan').read(worldviewFallbackKeyProvider), '1830_fantasy');
      expect(container(loaded: true, selected: 'aces_high').read(worldviewFallbackKeyProvider), isNull);
    });

    test('after the move nothing more changes', () async {
      final c = container(loaded: true, selected: '2150_scifi');
      final key = c.read(worldviewFallbackKeyProvider)!;
      await c.read(selectedWorldviewKeyProvider.notifier).select(key);
      expect(c.read(selectedWorldviewKeyProvider), '1830_fantasy');
      expect(c.read(worldviewFallbackKeyProvider), isNull);
    });
  });

  testWidgets('the world screen lists only the shown worlds', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        gameConfigProvider.overrideWithValue(GameConfigModel.fromJson(_liveLike())),
        gameConfigLoadedProvider.overrideWithValue(true),
        hiveStorageServiceProvider.overrideWithValue(_Storage({'locale': 'ja'})),
      ],
      child: const MaterialApp(
        locale: Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: WorldSettingSelectionScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    for (final title in ['ファンタジー戦争', '制空戦', '海戦']) {
      expect(find.text(title), findsWidgets, reason: title);
    }
    for (final title in ['最後の日', '戦国時代', '宇宙征服']) {
      expect(find.text(title), findsNothing, reason: title);
    }
  });
}
