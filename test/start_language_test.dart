// The app opens in the phone's language until the user picks one in Settings:
// Japanese on a phone set to Japanese, English on every other phone. The client
// asked for this on 9 Dec 2026, for the release in English-speaking countries;
// before that, every new install opened in Japanese.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/features/settings/settings_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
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

/// Storage that fails, as Hive does when its box is not open.
class _BrokenStorage extends HiveStorageService {
  @override
  dynamic getSetting(String key, {dynamic defaultValue}) => throw StateError('box not open');
}

ProviderContainer _phone(Locale phone, {HiveStorageService? storage}) {
  final container = ProviderContainer(overrides: [
    deviceLocaleProvider.overrideWithValue(phone),
    hiveStorageServiceProvider.overrideWithValue(storage ?? _Storage({})),
  ]);
  addTearDown(container.dispose);
  return container;
}

Locale _opensIn(Locale phone, {Map<String, dynamic>? saved, HiveStorageService? storage}) =>
    _phone(phone, storage: storage ?? _Storage(saved ?? {})).read(localeProvider);

void main() {
  group('before the user picks a language, the app follows the phone', () {
    test('a phone set to Japanese opens in Japanese', () {
      expect(_opensIn(const Locale('ja', 'JP')), const Locale('ja'));
      expect(_opensIn(const Locale('ja')), const Locale('ja'));
    });

    test('a phone set to English opens in English, in every release country', () {
      for (final phone in const [
        Locale('en', 'US'),
        Locale('en', 'CA'),
        Locale('en', 'AU'),
        Locale('en', 'NZ'),
        Locale('en', 'JP'),
        Locale('en'),
      ]) {
        expect(_opensIn(phone), const Locale('en'), reason: '$phone');
      }
    });

    test('a phone in any other language opens in English', () {
      for (final phone in const [
        Locale('fr', 'CA'),
        Locale('es', 'US'),
        Locale('mi', 'NZ'),
        Locale('ko', 'KR'),
        Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant', countryCode: 'TW'),
        Locale.fromSubtags(), // no language reported ("und")
      ]) {
        expect(_opensIn(phone), const Locale('en'), reason: '$phone');
      }
    });

    test('if the storage fails, the phone still decides', () {
      expect(_opensIn(const Locale('ja', 'JP'), storage: _BrokenStorage()), const Locale('ja'));
      expect(_opensIn(const Locale('en', 'US'), storage: _BrokenStorage()), const Locale('en'));
    });
  });

  group('a language picked in Settings wins from then on', () {
    test('Japanese picked on an English phone', () {
      expect(_opensIn(const Locale('en', 'US'), saved: {'locale': 'ja'}), const Locale('ja'));
    });

    test('English picked on a Japanese phone', () {
      expect(_opensIn(const Locale('ja', 'JP'), saved: {'locale': 'en'}), const Locale('en'));
    });

    test('a saved language the app does not have is ignored', () {
      expect(_opensIn(const Locale('ja', 'JP'), saved: {'locale': 'fr'}), const Locale('ja'));
      expect(_opensIn(const Locale('de', 'DE'), saved: {'locale': 'fr'}), const Locale('en'));
    });

    test('picking one switches at once and is saved', () async {
      final storage = _Storage({});
      final container = _phone(const Locale('en', 'US'), storage: storage);
      expect(container.read(localeProvider), const Locale('en'));

      await container.read(settingsControllerProvider.notifier).setLocale('ja');

      expect(container.read(localeProvider), const Locale('ja'));
      expect(storage.settings['locale'], 'ja');
    });
  });

  test('the phone\'s language is read without a widget binding', () {
    // Not overridden here: the real provider asks dart:ui's PlatformDispatcher,
    // which needs no widget binding.
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(deviceLocaleProvider).languageCode, isNotEmpty);
  });
}
