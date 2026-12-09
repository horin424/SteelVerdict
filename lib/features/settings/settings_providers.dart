import 'dart:ui' show PlatformDispatcher;

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../auth/auth_providers.dart';
import '../splash/splash_providers.dart';
import '../../services/sound/sound_service_provider.dart';

/// The languages this app ships translations for. Keep in sync with
/// `supportedLocales` in app.dart and the .arb files in core/l10n.
const Set<String> kSupportedLanguageCodes = {'en', 'ja'};

/// The language the app opens in until the user picks one in Settings: the
/// phone's own language if the app has it, else English. So a phone set to
/// Japanese opens in Japanese, and every other phone in English.
///
/// The client asked for this on 2026-12-09, for the release in English-speaking
/// countries. From 2026-08-22 until then every new install opened in Japanese,
/// whatever the phone's language (Yoshimoto's request while the app was for
/// Japan only).
Locale startLocaleFor(Locale phone) {
  final code = phone.languageCode;
  return Locale(kSupportedLanguageCodes.contains(code) ? code : 'en');
}

/// The phone's language: the first one in its list. Tests override it.
final deviceLocaleProvider =
    Provider<Locale>((ref) => PlatformDispatcher.instance.locale);

// Locale provider
final localeProvider = StateProvider<Locale>((ref) {
  try {
    final storageService = ref.read(hiveStorageServiceProvider);
    // No defaultValue on purpose: a missing key means the user has never
    // chosen, which is not the same as having chosen a language. Whatever they
    // pick in Settings is saved and wins from then on.
    final savedLocale = storageService.getSetting('locale') as String?;
    if (savedLocale != null && kSupportedLanguageCodes.contains(savedLocale)) {
      return Locale(savedLocale);
    }
  } catch (_) {
    // Storage not readable: open in the phone's language, as on a new install.
  }
  return startLocaleFor(ref.read(deviceLocaleProvider));
});

// Settings controller state
class SettingsControllerState {
  final bool isClearingData;
  final bool soundEnabled;
  final double bgmVolume;
  final double sfxVolume;
  final String? message;

  const SettingsControllerState({
    this.isClearingData = false,
    this.soundEnabled = true,
    this.bgmVolume = 0.35,
    this.sfxVolume = 0.7,
    this.message,
  });

  SettingsControllerState copyWith({
    bool? isClearingData,
    bool? soundEnabled,
    double? bgmVolume,
    double? sfxVolume,
    String? message,
  }) {
    return SettingsControllerState(
      isClearingData: isClearingData ?? this.isClearingData,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      bgmVolume: bgmVolume ?? this.bgmVolume,
      sfxVolume: sfxVolume ?? this.sfxVolume,
      message: message,
    );
  }
}

class SettingsController extends StateNotifier<SettingsControllerState> {
  final Ref _ref;

  SettingsController(this._ref) : super(const SettingsControllerState()) {
    // Load persisted sound setting + volume levels
    try {
      final storage = _ref.read(hiveStorageServiceProvider);
      final saved = storage.getSetting('sound', defaultValue: true) as bool? ?? true;
      final bgm = (storage.getSetting('bgm_volume', defaultValue: 0.35) as num?)?.toDouble() ?? 0.35;
      final sfx = (storage.getSetting('sfx_volume', defaultValue: 0.7) as num?)?.toDouble() ?? 0.7;
      state = state.copyWith(soundEnabled: saved, bgmVolume: bgm, sfxVolume: sfx);
    } catch (_) {}
  }

  Future<void> setLocale(String languageCode) async {
    _ref.read(localeProvider.notifier).state = Locale(languageCode);
    try {
      final storageService = _ref.read(hiveStorageServiceProvider);
      await storageService.saveSetting('locale', languageCode);
    } catch (e) {
      debugPrint('Failed to save locale: $e');
    }
  }

  Future<void> setSound(bool value) async {
    state = state.copyWith(soundEnabled: value);
    try {
      final storage = _ref.read(hiveStorageServiceProvider);
      await storage.saveSetting('sound', value);
      await _ref.read(soundServiceProvider).setEnabled(value);
    } catch (e) {
      debugPrint('setSound error: $e');
    }
  }

  Future<void> setBgmVolume(double value) async {
    state = state.copyWith(bgmVolume: value);
    try {
      final storage = _ref.read(hiveStorageServiceProvider);
      await storage.saveSetting('bgm_volume', value);
      await _ref.read(soundServiceProvider).setBgmVolume(value);
    } catch (e) {
      debugPrint('setBgmVolume error: $e');
    }
  }

  Future<void> setSfxVolume(double value) async {
    state = state.copyWith(sfxVolume: value);
    try {
      final storage = _ref.read(hiveStorageServiceProvider);
      await storage.saveSetting('sfx_volume', value);
      await _ref.read(soundServiceProvider).setSfxVolume(value);
    } catch (e) {
      debugPrint('setSfxVolume error: $e');
    }
  }

  Future<bool> clearAllData() async {
    state = state.copyWith(isClearingData: true);
    try {
      final storageService = _ref.read(hiveStorageServiceProvider);
      await storageService.clearAll();
      state = state.copyWith(isClearingData: false, message: 'All data cleared.');
      return true;
    } catch (e) {
      state = state.copyWith(isClearingData: false, message: 'Failed to clear data: $e');
      return false;
    }
  }

  /// Deletes the account on the server (Firebase Auth login + Firestore user
  /// doc), clears its data on the phone, then signs the phone out.
  ///
  /// The server removes the login, but the phone keeps its saved sign-in, so
  /// without the sign-out the app reopened on the deleted account (and with
  /// one world). Local data is cleared before the sign-out because clearAll()
  /// removes only the signed-in account's data.
  Future<bool> deleteAccount() async {
    state = state.copyWith(isClearingData: true, message: null);
    try {
      await _ref.read(deleteAccountCallProvider)();
      final storageService = _ref.read(hiveStorageServiceProvider);
      await storageService.clearAll();
    } catch (e) {
      state = state.copyWith(
        isClearingData: false,
        message: 'Failed to delete account: $e',
      );
      return false;
    }
    try {
      await _ref.read(authServiceProvider).signOut();
    } catch (e) {
      // The account is already gone on the server, so it still counts as
      // deleted: the saved sign-in stops working when its token expires.
      debugPrint('deleteAccount: sign-out failed: $e');
    }
    state = state.copyWith(isClearingData: false, message: 'Account deleted.');
    return true;
  }
}

/// Calls the server's deleteAccount function (removes the login and the
/// Firestore user doc). Tests replace it.
final deleteAccountCallProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    await FirebaseFunctions.instance.httpsCallable('deleteAccount').call();
  };
});

final settingsControllerProvider =
    StateNotifierProvider<SettingsController, SettingsControllerState>((ref) {
  return SettingsController(ref);
});
