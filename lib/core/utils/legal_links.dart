import 'dart:io' show Platform;
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// The terms and the privacy policy. They are on the website only, so that no
/// version of the app shows an old text. The pages are in admin-web/ and go
/// online with the live project's hosting deploy. If they are hosted elsewhere,
/// change [_site] only.
class LegalLinks {
  LegalLinks._();

  static const String _site = 'https://steelverdict-81c34.web.app';
  static const String termsOfUse = '$_site/terms.html';
  static const String privacyPolicy = '$_site/privacy.html';

  /// Must match android/app/build.gradle.kts applicationId.
  static const String _androidPackage = 'app.steelverdict.game';

  /// The store's own page for managing and cancelling subscriptions.
  static String get manageSubscriptions => !kIsWeb && Platform.isIOS
      ? 'https://apps.apple.com/account/subscriptions'
      : 'https://play.google.com/store/account/subscriptions?package=$_androidPackage';

  /// The website's pages begin with the Japanese text and have the English one
  /// below it: the address of [page] at the text in [languageCode]. Addresses
  /// elsewhere stay as they are.
  static String inLanguage(String page, String languageCode) =>
      page.startsWith(_site) && languageCode == 'en' ? '$page#en' : page;

  /// Opens [url] outside the app; false when it couldn't be opened.
  static Future<bool> open(String url) async {
    try {
      return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('Could not open $url: $e');
      return false;
    }
  }
}
