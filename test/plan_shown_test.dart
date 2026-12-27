// What the app says about the player's plan is what the server has.
//
// Until 27 Dec 2026 the profile said "Free" to every guest, also after they had
// bought a plan: a purchase that looked lost. And a plan that ended while the
// game stayed open was still called the current plan until a battle or a
// restart: the shop didn't sell it again.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/auth/account_watch.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/game_mode_selection/widgets/game_mode_card.dart';
import 'package:strategy_game/features/shop/widgets/subscription_plan_card.dart';
import 'whole_app.dart';

/// The plan's name at the top of the profile, under the player's name.
String planInProfile(WidgetTester tester) => tester
    .widgetList<Text>(
      find.descendant(
        of: find.byWidgetPredicate(
          (w) => '${w.runtimeType}' == '_ProfileHeader',
        ),
        matching: find.byType(Text),
      ),
    )
    .elementAt(1)
    .data!;

/// The product of the plan that the shop calls the current one, or null.
String? currentPlanInShop(WidgetTester tester) => [
  for (final card in tester.widgetList<SubscriptionPlanCard>(
    find.byType(SubscriptionPlanCard, skipOffstage: false),
  ))
    if (card.isCurrentPlan) card.plan.productId,
].singleOrNull;

bool epicLocked(WidgetTester tester) => tester
    .widgetList<GameModeCard>(find.byType(GameModeCard))
    .singleWhere((card) => card.modeKey == 'epic')
    .isLocked;

class _User implements User {
  _User(this.uid);
  @override
  final String uid;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

const _commander = 'strategy_game_sub_500_monthly';
const _modes = '${RouteNames.gameModeSelection}/standard_001';

void main() {
  final ja = lookupAppLocalizations(const Locale('ja'));

  group('the profile names the plan', () {
    for (final lang in ['ja', 'en']) {
      final l10n = lookupAppLocalizations(Locale(lang));
      for (final (tier, name) in [
        ('free', l10n.subscriptionFree),
        ('sub500', l10n.subscriptionCommander),
        ('sub1000', l10n.subscriptionGeneral),
        ('sub3000', l10n.subscriptionWarlord),
      ]) {
        for (final email in [false, true]) {
          final player = email ? 'a player with email' : 'a guest';
          testWidgets('$player on $tier: "$name" ($lang)', (tester) async {
            await openApp(
              tester,
              [RouteNames.settings],
              lang: lang,
              email: email,
              account: {'subscriptionTier': tier},
            );
            expect(planInProfile(tester), name);
            // Only a guest is asked to link the account.
            expect(
              find.text(l10n.settingsLinkAccount),
              email ? findsNothing : findsOneWidget,
            );
            await closeApp(tester);
          });
        }
      }
    }
  });

  // On every page that says something about the plan.
  for (final (name, path, onPlan) in [
    (
      'shop',
      [RouteNames.home, RouteNames.shop],
      (WidgetTester tester) => currentPlanInShop(tester) == _commander,
    ),
    (
      'profile',
      [RouteNames.settings],
      (WidgetTester tester) =>
          planInProfile(tester) == ja.subscriptionCommander,
    ),
    (
      'modes',
      [RouteNames.home, _modes],
      (WidgetTester tester) => !epicLocked(tester),
    ),
  ]) {
    group('$name: the plan ends and begins', () {
      Future<ServerAccount> open(WidgetTester tester) async {
        final server = ServerAccount({'subscriptionTier': 'sub500'});
        await openApp(
          tester,
          path,
          size: const Size(390, 1200),
          config: gameWithEveryType(),
          server: server,
        );
        expect(onPlan(tester), isTrue);
        return server;
      }

      testWidgets('while the page is open', (tester) async {
        final server = await open(tester);
        for (final tier in ['free', 'sub500']) {
          server.change({'subscriptionTier': tier});
          await settle(tester);
          expect(onPlan(tester), tier == 'sub500', reason: tier);
        }
        await closeApp(tester);
      });

      // The usual way: phones keep a game in memory for days. Android 16 lets
      // it onto the network again only a moment after it came back.
      testWidgets('while another app is in front', (tester) async {
        final server = await open(tester);
        for (final tier in ['free', 'sub500']) {
          leave(tester);
          server
            ..connection = false
            ..change({'subscriptionTier': tier});
          comeBack(tester);
          await settle(tester);
          expect(onPlan(tester), tier != 'sub500', reason: 'before $tier');

          server.connection = true;
          await settle(tester);
          expect(onPlan(tester), tier == 'sub500', reason: tier);
        }
        await closeApp(tester);
      });
    });
  }

  testWidgets('a plan that ended can be bought again', (tester) async {
    final server = ServerAccount({'subscriptionTier': 'sub500'});
    await openApp(tester, [RouteNames.home, RouteNames.shop], server: server);
    int onSale() => tester
        .widgetList<ElevatedButton>(
          find.descendant(
            of: find.byType(SubscriptionPlanCard, skipOffstage: false),
            matching: find.byType(ElevatedButton, skipOffstage: false),
          ),
        )
        .where((button) => button.onPressed != null)
        .length;
    expect(onSale(), 2);

    server.change({'subscriptionTier': 'free'});
    await settle(tester);
    expect(find.text(ja.settingsCurrentPlan), findsNothing);
    expect(onSale(), 3);
    await closeApp(tester);
  });

  group('listening to the account', () {
    testWidgets('without a connection: what is shown stays', (tester) async {
      final server = ServerAccount({
        'subscriptionTier': 'sub500',
        'ticketCount': 27,
      });
      await openApp(tester, [RouteNames.settings], server: server);
      server.connection = false;
      leave(tester);
      comeBack(tester);
      await settle(tester);
      expect(planInProfile(tester), ja.subscriptionCommander);
      expect(find.text('27 ${ja.tickets}'), findsOneWidget);
      await openPage(tester, RouteNames.shop);
      expect(currentPlanInShop(tester), _commander);
      await closeApp(tester);
    });

    testWidgets('nothing new for the player: no page changes', (tester) async {
      final server = ServerAccount({'lastLoginAt': 1});
      await openApp(tester, [RouteNames.home], server: server);
      expect(find.text(ja.homeReady), findsOneWidget);

      server.change({'lastLoginAt': 2});
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(find.text(ja.homeReady), findsOneWidget, reason: 'frame $i');
      }
      expect(server.reads, 1);
      await closeApp(tester);
    });

    testWidgets('something new: nothing else blinks', (tester) async {
      final server = ServerAccount({'subscriptionTier': 'sub500'});
      await openApp(
        tester,
        [RouteNames.home],
        config: gameWithEveryType(),
        server: server,
      );
      // Tickets arrive, and reading the account takes half a second.
      Future<void> tickets(int count, void Function(String when) look) async {
        final answer = Completer<void>();
        server
          ..arrives = answer.future
          ..change({'subscriptionTier': 'sub500', 'ticketCount': count});
        for (var i = 0; i < 40; i++) {
          if (i == 25) answer.complete();
          await tester.pump(const Duration(milliseconds: 20));
          look('$count tickets, frame $i');
        }
      }

      await tickets(27, (when) {
        expect(find.text(ja.homeReady), findsOneWidget, reason: when);
      });
      expect(find.text('27'), findsOneWidget);
      await openPage(tester, _modes);
      await tickets(28, (when) {
        expect(epicLocked(tester), isFalse, reason: when);
      });
      await closeApp(tester);
    });

    testWidgets('not read a second time at the start', (tester) async {
      final answer = Completer<void>();
      final server = ServerAccount({
        'subscriptionTier': 'sub500',
      }, answer.future);
      await openApp(tester, [RouteNames.settings], server: server);
      answer.complete();
      await settle(tester);
      expect(planInProfile(tester), ja.subscriptionCommander);
      expect(server.reads, 1);
      await closeApp(tester);
    });

    testWidgets('an account that the server makes after the sign-in', (
      tester,
    ) async {
      final server = ServerAccount(null);
      await openApp(tester, [RouteNames.settings], server: server);
      server.change({'ticketCount': 27});
      await settle(tester);
      expect(find.text('27 ${ja.tickets}'), findsOneWidget);
      await closeApp(tester);
    });

    testWidgets('a deleted account is not asked for again', (tester) async {
      final server = ServerAccount({'subscriptionTier': 'sub500'});
      await openApp(tester, [RouteNames.settings], server: server);
      server.change(null);
      await settle(tester);
      expect(planInProfile(tester), ja.subscriptionCommander);
      expect(server.reads, 1);
      await closeApp(tester);
    });

    testWidgets('refused by the server: what is shown stays', (tester) async {
      final server = ServerAccount({'subscriptionTier': 'sub500'});
      await openApp(tester, [RouteNames.settings], server: server);
      server.refuse();
      await settle(tester);
      expect(planInProfile(tester), ja.subscriptionCommander);
      await closeApp(tester);
    });

    testWidgets('only while somebody is signed in', (tester) async {
      final nobody = ServerAccount();
      await openApp(tester, [RouteNames.auth], signedIn: false, server: nobody);
      expect(nobody.reads, 0);
      expect(nobody.heard, isEmpty);
      await closeApp(tester);
    });

    test('only to the account that is signed in', () async {
      final server = ServerAccount();
      final signIn = StreamController<User?>();
      final container = ProviderContainer(
        overrides: [
          authStateChangesProvider.overrideWith((ref) => signIn.stream),
          firestoreServiceProvider.overrideWithValue(server),
        ],
      );
      container.listen(accountWatchProvider, (_, _) {});
      for (final uid in ['alice', 'bob', null, 'alice']) {
        signIn.add(uid == null ? null : _User(uid));
        await pumpEventQueue();
        expect(server.heard, [?uid]);
      }
      container.dispose();
      await pumpEventQueue();
      expect(server.heard, isEmpty);
    });
  });
}
