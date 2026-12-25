import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The app stays upright when the phone is turned. Until 25 Dec 2026 it turned
/// with the phone, and sideways the start screen was cut off at the bottom.
void main() {
  test('iPhone', () {
    final info = File('ios/Runner/Info.plist').readAsStringSync();
    final entries = {
      for (final entry in RegExp(
        r'<key>(UISupportedInterfaceOrientations.*?)</key>\s*'
        '<array>(.*?)</array>',
        dotAll: true,
      ).allMatches(info))
        entry[1]!: [
          for (final way in RegExp(
            '<string>(.*?)</string>',
          ).allMatches(entry[2]!))
            way[1]!,
        ],
    };
    // An entry for the iPad would win there, and Apple opens the app on one to
    // review it.
    expect(entries, {
      'UISupportedInterfaceOrientations': ['UIInterfaceOrientationPortrait'],
    });
  });

  group('Android', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    test('the app stays upright', () {
      final app = RegExp(
        r'<activity[^>]*android:name="\.MainActivity"[^>]*>',
      ).firstMatch(manifest)![0]!;
      expect(app, contains('android:screenOrientation="portrait"'));
    });

    test('Google Play still offers it to every device', () {
      // Without this, an app that stays upright is taken away from devices
      // that can't be held upright, such as some laptops.
      final needs = RegExp(
        r'<uses-feature[^>]*android:name="android\.hardware\.screen\.portrait"'
        '[^>]*>',
      ).firstMatch(manifest)?[0];
      expect(needs, isNotNull);
      expect(needs, contains('android:required="false"'));
    });
  });
}
