// Deleting the account signs the phone out, and the game config follows the
// sign-in. Before this, the phone kept its saved sign-in after a deletion (the
// app reopened on the deleted account), and after a sign-out and a sign-in the
// world list showed only the built-in default world until the app restarted:
// the one config listener failed when the player signed out (the rules let only
// signed-in players read system_config) and was never opened again.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/settings/settings_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/services/auth/auth_service.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';

/// Records sign-outs; nothing else is used here.
class _Auth implements AuthService {
  final List<String> log;
  final bool failSignOut;
  _Auth(this.log, {this.failSignOut = false});

  @override
  Future<void> signOut() async {
    log.add('signOut');
    if (failSignOut) throw Exception('network error');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

/// Records clearAll(); settings come back as their defaults.
class _Storage extends HiveStorageService {
  final List<String> log;
  _Storage(this.log);

  @override
  dynamic getSetting(String key, {dynamic defaultValue}) => defaultValue;

  @override
  Future<void> clearAll() async => log.add('clearAll');
}

/// Stands in for Firestore: each call opens a new listener.
class _Source {
  final listeners = <StreamController<GameConfigModel>>[];

  Stream<GameConfigModel> open() {
    final listener = StreamController<GameConfigModel>();
    listeners.add(listener);
    return listener.stream;
  }
}

Map<String, dynamic> _world(String title, String titleJa) => {
      'title': title,
      'titleJa': titleJa,
      'stats': const ['strength', 'wisdom', 'technology', 'artistry'],
    };

/// A config with several worlds, like live.
GameConfigModel _liveLike() => GameConfigModel.fromJson({
      'worldviews': {
        'last_breath': _world('Last Breath', '最後の日'),
        '1830_fantasy': _world('1830 Fantasy', 'ファンタジー戦争'),
        'aces_high': _world('Aces High', '制空戦'),
        '1830_naval': _world('1830 Naval', '海戦'),
      },
      'scenarios': <String, dynamic>{},
    });

void main() {
  group('deleting the account', () {
    ProviderContainer container(
      List<String> log, {
      Object? serverError,
      bool failSignOut = false,
    }) {
      final c = ProviderContainer(overrides: [
        hiveStorageServiceProvider.overrideWithValue(_Storage(log)),
        authServiceProvider.overrideWithValue(_Auth(log, failSignOut: failSignOut)),
        deleteAccountCallProvider.overrideWithValue(() async {
          log.add('server');
          if (serverError != null) throw serverError;
        }),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('deletes on the server, clears the phone, then signs out', () async {
      final log = <String>[];
      final c = container(log);

      final ok = await c.read(settingsControllerProvider.notifier).deleteAccount();

      expect(ok, isTrue);
      // clearAll() before the sign-out: it removes the signed-in account's data.
      expect(log, ['server', 'clearAll', 'signOut']);
      expect(c.read(settingsControllerProvider).isClearingData, isFalse);
      expect(c.read(settingsControllerProvider).message, 'Account deleted.');
    });

    test('if the server fails, the data and the sign-in stay', () async {
      final log = <String>[];
      final c = container(log, serverError: Exception('unavailable'));

      final ok = await c.read(settingsControllerProvider.notifier).deleteAccount();

      expect(ok, isFalse);
      expect(log, ['server']);
      expect(c.read(settingsControllerProvider).isClearingData, isFalse);
    });

    test('a failed sign-out still counts as deleted', () async {
      final log = <String>[];
      final c = container(log, failSignOut: true);

      final ok = await c.read(settingsControllerProvider.notifier).deleteAccount();

      expect(ok, isTrue);
      expect(log, ['server', 'clearAll', 'signOut']);
      expect(c.read(settingsControllerProvider).isClearingData, isFalse);
    });
  });

  group('the game config follows the sign-in', () {
    ProviderContainer container(StateProvider<String?> signedIn, _Source source) {
      final c = ProviderContainer(overrides: [
        localDataUidProvider.overrideWith((ref) => ref.watch(signedIn)),
        gameConfigSourceProvider.overrideWithValue(source.open),
      ]);
      addTearDown(c.dispose);
      // A screen showing the worlds keeps the providers alive.
      c.listen(gameConfigProvider, (_, _) {});
      return c;
    }

    test('no listener while signed out; the first sign-in opens one', () async {
      final signedIn = StateProvider<String?>((ref) => null);
      final source = _Source();
      final c = container(signedIn, source);

      expect(source.listeners, isEmpty);
      expect(c.read(gameConfigLoadedProvider), isFalse);
      expect(c.read(gameConfigProvider).worldviews, hasLength(1)); // built-in default

      c.read(signedIn.notifier).state = 'uidAlice';
      c.read(gameConfigProvider);
      expect(source.listeners, hasLength(1));

      final live = _liveLike();
      source.listeners.single.add(live);
      await pumpEventQueue();
      expect(c.read(gameConfigLoadedProvider), isTrue);
      expect(c.read(gameConfigProvider), same(live));
    });

    test('after a sign-out and a sign-in the full world list is back, no restart',
        () async {
      final signedIn = StateProvider<String?>((ref) => 'uidAlice');
      final source = _Source();
      final c = container(signedIn, source);
      final live = _liveLike();
      source.listeners.single.add(live);
      await pumpEventQueue();
      expect(c.read(gameConfigProvider).worldviews.length, greaterThan(1));

      // Signing out: Firestore fails the listener (permission denied), and the
      // provider closes it.
      source.listeners.single.addError(Exception('permission-denied'));
      c.read(signedIn.notifier).state = null;
      await pumpEventQueue();
      expect(source.listeners.single.hasListener, isFalse);
      expect(c.read(gameConfigProvider), same(live)); // not the one-world default

      // Signing in again (here another account): a new listener.
      c.read(signedIn.notifier).state = 'uidBob';
      expect(c.read(gameConfigProvider), same(live)); // kept while it starts
      expect(c.read(gameConfigLoadedProvider), isTrue);
      expect(source.listeners, hasLength(2));
      expect(source.listeners.last.hasListener, isTrue);

      final updated = _liveLike();
      source.listeners.last.add(updated);
      await pumpEventQueue();
      expect(c.read(gameConfigProvider), same(updated));
    });

    test('a listener error keeps the last config', () async {
      final signedIn = StateProvider<String?>((ref) => 'uidAlice');
      final source = _Source();
      final c = container(signedIn, source);
      final live = _liveLike();
      source.listeners.single.add(live);
      await pumpEventQueue();

      source.listeners.single.addError(Exception('unavailable'));
      await pumpEventQueue();

      expect(c.read(gameConfigProvider), same(live));
      expect(c.read(gameConfigLoadedProvider), isTrue);
    });
  });
}
