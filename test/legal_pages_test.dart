// The app's links to the terms and the privacy policy. The profile had a copy of
// the policy of its own, months older than the one on the website. All links
// open the website now, at the player's language: its pages begin with the
// Japanese text.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'opened_links.dart';
import 'whole_app.dart';

Future<void> _tap(WidgetTester tester, Finder button) async {
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await settle(tester);
}

void main() {
  setUpAll(loadAppFonts);

  for (final (lang, place) in [('ja', ''), ('en', '#en')]) {
    final l10n = lookupAppLocalizations(Locale(lang));
    final terms = '$website/terms.html$place';
    final policy = '$website/privacy.html$place';

    testWidgets('from the profile ($lang)', (tester) async {
      final opened = noteOpenedLinks(tester);
      await openApp(tester, [RouteNames.settings], lang: lang);
      await _tap(tester, find.text(l10n.settingsPrivacyPolicy));
      expect(opened, [policy]);
      // The player is still on the profile when they come back.
      expect(find.text(l10n.settingsHelpCenter), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('from the notice about the AI ($lang)', (tester) async {
      final opened = noteOpenedLinks(tester);
      await openApp(tester, [RouteNames.settings], lang: lang);
      await _tap(tester, find.text(l10n.aiNoticeTitle));
      await _tap(
        tester,
        find.widgetWithText(TextButton, l10n.settingsPrivacyPolicy),
      );
      expect(opened, [policy]);
      await closeApp(tester);
    });

    testWidgets('from the shop ($lang)', (tester) async {
      final opened = noteOpenedLinks(tester);
      await openApp(tester, [RouteNames.home, RouteNames.shop], lang: lang);
      await tester.scrollUntilVisible(
        find.text(l10n.shopTermsOfUse),
        100,
        scrollable: find.byType(Scrollable).last,
      );
      for (final label in [
        l10n.shopTermsOfUse,
        l10n.settingsPrivacyPolicy,
        l10n.shopManageSubscriptions,
      ]) {
        await _tap(tester, find.widgetWithText(TextButton, label));
      }
      expect(opened, [
        terms,
        policy,
        // The store's own page, which knows the player's language.
        'https://play.google.com/store/account/subscriptions'
            '?package=app.steelverdict.game',
      ]);
      await closeApp(tester);
    });

    testWidgets('says so when the page cannot be opened ($lang)', (
      tester,
    ) async {
      noteOpenedLinks(tester, works: false);
      await openApp(tester, [RouteNames.settings], lang: lang);
      await _tap(tester, find.text(l10n.settingsPrivacyPolicy));
      expect(find.text(l10n.linkOpenFailed), findsOneWidget);
      await closeApp(tester);
    });
  }
}
