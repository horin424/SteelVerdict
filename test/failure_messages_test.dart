// What the player is told when something can't be done. The app said nothing
// when the daily ticket couldn't be claimed, when the store gave no prices and
// when there was no strategy to save.
import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/widgets/input_dialog.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/home/home_providers.dart';
import 'package:strategy_game/models/scenario_model.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/services/analytics/analytics_service.dart';
import 'contrast.dart';
import 'whole_app.dart';

const smallest = Size(320, 568);

class _NoAnalytics implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// Scrolls until [text] is there: a long page builds only what is near the
/// screen.
Future<void> scrollTo(WidgetTester tester, String text, {double by = 100}) =>
    tester.scrollUntilVisible(
      find.text(text),
      by,
      scrollable: find.byType(Scrollable).first,
    );

Future<void> tap(WidgetTester tester, String text) async {
  if (find.text(text).evaluate().isEmpty) await scrollTo(tester, text);
  await tester.ensureVisible(find.text(text));
  await tester.pump();
  await tester.tap(find.text(text));
  await settle(tester);
}

/// [message] is on the screen, whole and easy to read.
Future<void> expectReadable(WidgetTester tester, String message) async {
  final text = find.text(message);
  expect(text, findsOneWidget);
  expectNoOverflow(tester, message);
  expectInSight(tester, text, message);
  final measured = await contrastOnScreen(tester, text.evaluate().single);
  expect(measured, greaterThanOrEqualTo(4.5), reason: message);
}

void main() {
  setUpAll(loadAppFonts);

  for (final lang in ['ja', 'en']) {
    final l10n = lookupAppLocalizations(Locale(lang));

    group('the daily ticket ($lang)', () {
      final failed = lang == 'ja'
          ? 'デイリー報酬を受け取れませんでした。通信状況を確認して、もう一度お試しください。'
          : "The daily reward couldn't be claimed. Check your connection and "
                'try again.';
      final button = l10n.homeDailyMissions;

      testWidgets('without a connection', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        await openApp(
          tester,
          [RouteNames.home],
          size: smallest,
          lang: lang,
          claimDaily: () async =>
              throw FirebaseFunctionsException(code: 'unknown', message: ''),
        );
        await tap(tester, button);
        await expectReadable(tester, failed);
        expect(find.text(l10n.homeReady), findsOneWidget);

        // It can be tried again.
        await tester.pump(const Duration(seconds: 5));
        await settle(tester);
        expect(find.text(failed), findsNothing);
        await tap(tester, button);
        expect(find.text(failed), findsOneWidget);
        await closeApp(tester);
      });

      testWidgets('claimed on another phone', (tester) async {
        final account = <String, dynamic>{};
        await openApp(
          tester,
          [RouteNames.home],
          lang: lang,
          account: account,
          claimDaily: () async {
            account['lastDailyRewardAt'] =
                DateTime.now().millisecondsSinceEpoch;
            throw FirebaseFunctionsException(
              code: 'already-exists',
              message: 'Daily reward already claimed today.',
            );
          },
        );
        expect(find.text(l10n.homeReady), findsOneWidget);
        await tap(tester, button);
        expect(find.text(l10n.homeDailyAlreadyClaimed), findsOneWidget);
        expect(find.text(l10n.homeReady), findsNothing);
        await closeApp(tester);
      });

      testWidgets('claimed', (tester) async {
        final account = <String, dynamic>{'ticketCount': 27};
        await openApp(
          tester,
          [RouteNames.home],
          lang: lang,
          account: account,
          claimDaily: () async {
            account['ticketCount'] = 28;
            account['lastDailyRewardAt'] =
                DateTime.now().millisecondsSinceEpoch;
            return {'ticketsAdded': 1};
          },
        );
        await tap(tester, button);
        expect(find.text(l10n.homeDailySuccess(1)), findsOneWidget);
        expect(find.text(l10n.homeReady), findsNothing);
        await scrollTo(tester, '28', by: -100);
        await closeApp(tester);
      });
    });

    group('the shop when the store gives no prices ($lang)', () {
      final message = lang == 'ja'
          ? 'ストアから価格を取得できませんでした。通信状況を確認して、もう一度お試しください。'
          : "The prices couldn't be loaded from the store. Check your "
                'connection and try again.';

      testWidgets('says so and asks again', (tester) async {
        var answer = Future.value(<ProductDetails>[]);
        var asked = 0;
        await openApp(
          tester,
          [RouteNames.home, RouteNames.shop],
          lang: lang,
          store: () {
            asked++;
            return answer;
          },
        );
        await onEveryPhone(
          tester,
          (where) async => expect(find.text(message), findsOneWidget),
        );
        await onEveryPhone(tester, (where) async {
          if (where.contains('sideways')) return;
          await expectReadable(tester, message);
        });

        // Still nothing.
        await tap(tester, l10n.retry);
        expect(asked, 2);
        expect(find.text(message), findsOneWidget);

        // While the store is asked, a second press asks nothing.
        final later = Completer<List<ProductDetails>>();
        answer = later.future;
        await tap(tester, l10n.retry);
        await tap(tester, l10n.retry);
        expect(asked, 3);
        expect(find.text(message), findsOneWidget);

        later.complete(storePrices);
        await settle(tester);
        expect(find.text(message), findsNothing);
        expect(find.text(l10n.retry), findsNothing);
        expect(find.text('¥240'), findsOneWidget);
        expect(find.text('—'), findsNothing);
        await closeApp(tester);
      });

      testWidgets('in the window that opens a scenario', (tester) async {
        final locked = ScenarioModel.defaults().firstWhere(
          (s) => s.scenarioId == 'scenario_003',
        );
        var prices = <ProductDetails>[];
        await openApp(
          tester,
          [RouteNames.home, '${RouteNames.scenarios}/standard'],
          lang: lang,
          store: () async => prices,
        );
        await tap(tester, locked.localizedTitle(lang));
        await onEveryPhone(tester, (where) async {
          for (final text in [message, l10n.retry, l10n.cancel]) {
            await tester.ensureVisible(find.text(text));
            await tester.pump();
            expectInSight(tester, find.text(text), where);
          }
        });
        prices = storePrices;
        await tap(tester, l10n.retry);
        expect(find.text(message), findsNothing);
        expect(find.text('¥480'), findsOneWidget);
        await closeApp(tester);
      });
    });
  }

  final l10n = lookupAppLocalizations(const Locale('en'));

  testWidgets('a second tap does not claim the daily ticket twice', (
    tester,
  ) async {
    final server = Completer<Map<String, dynamic>>();
    var calls = 0;
    await openApp(
      tester,
      [RouteNames.home],
      lang: 'en',
      claimDaily: () {
        calls++;
        return server.future;
      },
    );
    await tap(tester, l10n.homeDailyMissions);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text(l10n.homeReady), findsNothing);
    await tap(tester, l10n.homeDailyMissions);
    expect(calls, 1);

    server.complete({'ticketsAdded': 1});
    await settle(tester);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text(l10n.homeDailySuccess(1)), findsOneWidget);
    await closeApp(tester);
  });

  testWidgets("the server decides while the player's data is on its way", (
    tester,
  ) async {
    final data = Completer<void>();
    var calls = 0;
    await openApp(
      tester,
      [RouteNames.home],
      lang: 'en',
      accountArrives: data.future,
      claimDaily: () async {
        calls++;
        return {'ticketsAdded': 1};
      },
    );
    await tap(tester, l10n.homeDailyMissions);
    expect(find.text(l10n.homeDailyAlreadyClaimed), findsNothing);
    expect(calls, 1);
    data.complete();
    await settle(tester);
    expect(find.text(l10n.homeDailySuccess(1)), findsOneWidget);
    await closeApp(tester);
  });

  for (final (day, claimed, answer) in [
    ('yesterday', DateTime.now().subtract(const Duration(days: 1)), 1),
    ('today', DateTime.now(), 0),
  ]) {
    test('claimed $day, in an app left open since then', () async {
      final app = ProviderContainer(
        overrides: [
          currentUserModelProvider.overrideWith(
            (ref) async =>
                UserModel.empty('u1').copyWith(lastDailyRewardAt: claimed),
          ),
          dailyRewardAvailableProvider.overrideWith((ref) => false),
          claimDailyCallProvider.overrideWithValue(
            () async => {'ticketsAdded': 1},
          ),
          analyticsServiceProvider.overrideWithValue(_NoAnalytics()),
        ],
      );
      addTearDown(app.dispose);
      await app.read(currentUserModelProvider.future);
      final home = app.read(homeControllerProvider.notifier);
      expect(await home.claimDailyReward(), answer);
    });
  }

  testWidgets('claimed today already: the server is not asked', (tester) async {
    var calls = 0;
    await openApp(
      tester,
      [RouteNames.home],
      lang: 'en',
      account: {'lastDailyRewardAt': DateTime.now().millisecondsSinceEpoch},
      claimDaily: () async {
        calls++;
        return {'ticketsAdded': 1};
      },
    );
    await tap(tester, l10n.homeDailyMissions);
    expect(find.text(l10n.homeDailyAlreadyClaimed), findsOneWidget);
    expect(calls, 0);
    await closeApp(tester);
  });

  testWidgets('the shop is silent while the store has not answered', (
    tester,
  ) async {
    final store = Completer<List<ProductDetails>>();
    await openApp(
      tester,
      [RouteNames.home, RouteNames.shop],
      lang: 'en',
      store: () => store.future,
    );
    expect(find.text(l10n.retry), findsNothing);
    store.complete(storePrices);
    await settle(tester);
    expect(find.text(l10n.retry), findsNothing);
    expect(find.text('¥240'), findsOneWidget);
    await closeApp(tester);
  });

  // One failed try left the shop without prices until the app was restarted.
  testWidgets(
    'the shop asks the store again each time until it has the prices',
    (tester) async {
      var prices = <ProductDetails>[];
      var asked = 0;
      await openApp(
        tester,
        [RouteNames.home, RouteNames.shop],
        lang: 'en',
        store: () async {
          asked++;
          return prices;
        },
      );
      expect(find.text('¥240'), findsNothing);

      Future<void> openAgain() async {
        await tester.pageBack();
        await settle(tester);
        await openPage(tester, RouteNames.shop);
      }

      prices = storePrices;
      await openAgain();
      expect(find.text('¥240'), findsOneWidget);
      expect(asked, 2);
      await openAgain();
      expect(find.text('¥240'), findsOneWidget);
      expect(asked, 2, reason: 'the prices are known now');
      await closeApp(tester);
    },
  );

  for (final lang in ['ja', 'en']) {
    final l10n = lookupAppLocalizations(Locale(lang));
    group('saving a strategy ($lang)', () {
      final empty = lang == 'ja'
          ? '戦略を入力してから保存してください。'
          : 'Write your strategy first, then save it.';
      final battle = ['${RouteNames.battle}/scenario_001/normal'];
      final field = find.descendant(
        of: find.byType(InputDialog),
        matching: find.byType(TextField),
      );

      testWidgets('before one is written', (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        await openApp(
          tester,
          [RouteNames.home, ...battle],
          size: smallest,
          lang: lang,
        );
        await tap(tester, l10n.battleSaveStrategy);
        await expectReadable(tester, empty);
        await tester.pump(const Duration(seconds: 5));
        await settle(tester);

        await tester.enterText(find.byType(TextField), '  \n ');
        await settle(tester);
        await tap(tester, l10n.battleSaveStrategy);
        expect(find.text(empty), findsOneWidget);
        expect(find.byType(InputDialog), findsNothing);
        await closeApp(tester);
      });

      testWidgets('without a name', (tester) async {
        final strategies = <String, String>{};
        await openApp(
          tester,
          [RouteNames.home, ...battle],
          lang: lang,
          strategies: strategies,
        );
        await tester.enterText(find.byType(TextField), ' Hold the ridge. ');
        await settle(tester);
        await tap(tester, l10n.battleSaveStrategy);

        // The window stays until there is a name.
        await tap(tester, l10n.save);
        expect(find.byType(InputDialog), findsOneWidget);
        await tester.enterText(field, '   ');
        await settle(tester);
        await tap(tester, l10n.save);
        expect(find.byType(InputDialog), findsOneWidget);
        expect(strategies, isEmpty);

        await tester.enterText(field, ' Ridge ');
        await settle(tester);
        await tap(tester, l10n.save);
        expect(find.byType(InputDialog), findsNothing);
        expect(strategies, {'Ridge': 'Hold the ridge.'});
        expect(find.text(l10n.battleSaveStrategySuccess), findsOneWidget);
        await closeApp(tester);
      });

      testWidgets('cancelled', (tester) async {
        final strategies = <String, String>{};
        await openApp(
          tester,
          [RouteNames.home, ...battle],
          lang: lang,
          strategies: strategies,
        );
        await tester.enterText(find.byType(TextField), 'Hold the ridge.');
        await settle(tester);
        await tap(tester, l10n.battleSaveStrategy);
        await tester.enterText(field, 'Ridge');
        await settle(tester);
        await tap(tester, l10n.cancel);
        expect(find.byType(InputDialog), findsNothing);
        expect(strategies, isEmpty);
        expect(find.byType(SnackBar), findsNothing);
        await closeApp(tester);
      });
    });
  }
}
