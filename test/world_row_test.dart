// The row of worlds on the home screen always shows the chosen one. It used to
// start at the first world whatever was chosen: "1830 Fantasy World", where
// every player starts, was cut in half, and the naval world was out of sight.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/home/widgets/world_row.dart';
import 'package:strategy_game/features/settings/settings_providers.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'whole_app.dart';

/// The worlds of the live game, in its order, each with a scenario.
const worlds = {
  'last_breath': {'en': 'Last Breath', 'ja': '最後の日'},
  'aces_high': {'en': 'Aces High', 'ja': '制空戦'},
  '1830_fantasy': {'en': '1830 Fantasy World', 'ja': 'ファンタジー戦争'},
  '1830_naval': {'en': '1830 Naval Warfare', 'ja': '海戦'},
};

final config = GameConfigModel.fromJson({
  'worldviews': {
    for (final MapEntry(:key, value: title) in worlds.entries)
      key: {
        'title': title['en'],
        'titleJa': title['ja'],
        'stats': ['strength', 'wisdom'],
      },
  },
  'scenarios': {
    for (final key in worlds.keys)
      '${key}_001': {
        'title': 'The First Night',
        'worldviewKey': key,
        'difficulty': 1,
        'isFree': true,
        'isUnlocked': true,
      },
  },
});

final row = find.byWidgetPredicate(
  (widget) =>
      widget is Scrollable && widget.axisDirection == AxisDirection.right,
  skipOffstage: false,
);

Finder inRow(String title) =>
    find.descendant(of: row, matching: find.text(title));

/// How far a page or row is scrolled.
double scrolled(WidgetTester tester, Finder scrollable) =>
    tester.state<ScrollableState>(scrollable).position.pixels;

void main() {
  setUpAll(loadAppFonts);

  final page = find.byWidgetPredicate(
    (widget) =>
        widget is Scrollable && widget.axisDirection == AxisDirection.down,
  );

  for (final lang in ['ja', 'en']) {
    final l10n = lookupAppLocalizations(Locale(lang));

    for (final MapEntry(key: world, value: titles) in worlds.entries) {
      testWidgets('shows the chosen world: $world ($lang)', (tester) async {
        await openApp(
          tester,
          [RouteNames.home],
          lang: lang,
          world: world,
          config: config,
        );
        final chosen = inRow(titles[lang]!);
        expectInSight(tester, chosen, 'when the app opens');
        // On every phone, also right after it was turned.
        await onEveryPhone(tester, (where) async {
          if (where.contains('sideways')) {
            await tester.ensureVisible(chosen);
            await tester.pump();
          }
          expectInSight(tester, chosen, where);
        });
        await closeApp(tester);
      });
    }

    testWidgets('leaves the page itself at its top ($lang)', (tester) async {
      // Held sideways, the row is below the middle of the page.
      await openApp(
        tester,
        [RouteNames.home],
        lang: lang,
        size: const Size(568, 320),
        world: '1830_naval',
        config: config,
      );
      expect(scrolled(tester, page.first), 0);
      await closeApp(tester);
    });

    testWidgets('moves to a world when it is chosen ($lang)', (tester) async {
      await openApp(
        tester,
        [RouteNames.home],
        lang: lang,
        size: const Size(320, 568),
        world: 'last_breath',
        config: config,
      );
      expect(scrolled(tester, row), 0);

      // In the row itself, one after another to its end.
      for (final titles in worlds.values.skip(1)) {
        final before = scrolled(tester, page.first);
        await tester.tapAt(
          tester.getTopLeft(inRow(titles[lang]!)) + const Offset(3, 3),
        );
        await settle(tester);
        expectInSight(tester, inRow(titles[lang]!), titles[lang]!);
        expect(
          scrolled(tester, page.first),
          before,
          reason: 'the page itself stays where it is',
        );
      }

      // And on the page with all worlds, two pages back from the next one.
      await tester.tap(find.text(l10n.homeWorldSettingChange));
      await settle(tester);
      final first = worlds['last_breath']![lang]!;
      await tester.tap(find.text(first).last);
      await settle(tester);
      expect(find.text(l10n.battleTypeTitle), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await tester.binding.handlePopRoute();
        await settle(tester);
      }
      expectInSight(tester, inRow(first), 'back on the home screen');
      await closeApp(tester);
    });

    testWidgets('shows it in the other language too ($lang)', (tester) async {
      await openApp(
        tester,
        [RouteNames.home],
        lang: lang,
        size: const Size(320, 568),
        world: '1830_naval',
        config: config,
      );
      final other = lang == 'ja' ? 'en' : 'ja';
      ProviderScope.containerOf(
        tester.element(row),
      ).read(localeProvider.notifier).state = Locale(
        other,
      );
      await settle(tester);
      expectInSight(tester, inRow(worlds['1830_naval']![other]!), other);
      await closeApp(tester);
    });

    testWidgets('stays where the player moved it ($lang)', (tester) async {
      final account = <String, dynamic>{'ticketCount': 3};
      await openApp(
        tester,
        [RouteNames.home],
        lang: lang,
        world: '1830_naval',
        account: account,
        config: config,
        claimDaily: () async {
          account['ticketCount'] = 4;
          return const {'ticketsAdded': 1};
        },
      );
      expect(scrolled(tester, row), greaterThan(0));
      await tester.drag(row, const Offset(400, 0));
      await settle(tester);
      expect(scrolled(tester, row), 0);

      // Something else on the page changes: the number of tickets.
      await tester.tap(find.text(l10n.homeDailyMissions));
      await settle(tester);
      expect(find.text(l10n.homeDailySuccess(1)), findsOneWidget);
      expect(scrolled(tester, row), 0);
      await closeApp(tester);
    });
  }

  testWidgets('stays there when the same worlds arrive again', (tester) async {
    Future<void> show() => tester.pumpWidget(
      MaterialApp(
        home: WorldRow(
          titles: {for (final key in worlds.keys) key: 'The world of $key'},
          selectedKey: '1830_naval',
          onSelect: (_) {},
        ),
      ),
    );
    await show();
    await tester.pumpAndSettle();
    expect(scrolled(tester, row), greaterThan(0));
    await tester.drag(row, const Offset(2000, 0));
    await tester.pumpAndSettle();
    expect(scrolled(tester, row), 0);

    await show();
    await tester.pumpAndSettle();
    expect(scrolled(tester, row), 0);
  });
}
