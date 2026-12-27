// The label "READY" on the daily mission goes by the day in Japan. Until 27 Dec
// 2026 a game that stayed open past midnight there went on without it until a
// battle, a purchase or a restart: also for players whose plan brings 50
// tickets a day.
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/home/home_providers.dart';
import 'whole_app.dart';

/// The phone's clock. It goes on with the time of the test, and while the phone
/// sleeps: the game's timers stand still then.
class PhoneClock {
  PhoneClock(this._tester, DateTime start)
    : _ahead = start.difference(_tester.binding.clock.now());
  final WidgetTester _tester;
  Duration _ahead;

  DateTime now() => _tester.binding.clock.now().add(_ahead);
  void sleepUntil(DateTime moment) => _ahead += moment.difference(now());
}

/// A time in Japan.
DateTime japan(int day, int hour, [int minute = 0, int second = 0]) =>
    DateTime.utc(2026, 12, day, hour - 9, minute, second);

Map<String, dynamic> claimed(DateTime moment) => {
  'lastDailyRewardAt': moment.millisecondsSinceEpoch,
};

void main() {
  final ja = lookupAppLocalizations(const Locale('ja'));
  final ready = find.text(ja.homeReady);

  late PhoneClock clock;
  Future<void> open(
    WidgetTester tester,
    DateTime now,
    ServerAccount server, {
    Future<Map<String, dynamic>> Function()? claimDaily,
  }) {
    clock = PhoneClock(tester, now);
    return openApp(
      tester,
      [RouteNames.home],
      server: server,
      claimDaily: claimDaily,
      more: [clockProvider.overrideWithValue(clock.now)],
    );
  }

  Future<void> waitUntil(WidgetTester tester, DateTime moment) async {
    await tester.pump(moment.difference(clock.now()));
    await tester.pump();
  }

  testWidgets('comes at midnight in Japan while the game is open', (
    tester,
  ) async {
    await open(tester, japan(27, 23, 50), ServerAccount(claimed(japan(27, 8))));
    expect(ready, findsNothing);
    await waitUntil(tester, japan(27, 23, 59, 59));
    expect(ready, findsNothing);
    await waitUntil(tester, japan(28, 0));
    expect(ready, findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('is there when the player comes back the next morning', (
    tester,
  ) async {
    final server = ServerAccount(claimed(japan(27, 22)));
    await open(tester, japan(27, 23), server);
    leave(tester);
    clock.sleepUntil(japan(28, 7));
    comeBack(tester);
    await tester.pump();
    expect(ready, findsOneWidget);

    server.change(claimed(japan(28, 7)));
    await settle(tester);
    expect(ready, findsNothing);
    await waitUntil(tester, japan(28, 23, 59, 59));
    expect(ready, findsNothing);
    await waitUntil(tester, japan(29, 0));
    expect(ready, findsOneWidget);
    await closeApp(tester);
  });

  testWidgets('a game that stays open for days: one claim a day', (
    tester,
  ) async {
    final server = ServerAccount();
    var claims = 0;
    await open(
      tester,
      japan(27, 12),
      server,
      claimDaily: () async {
        claims++;
        server.change(claimed(clock.now()));
        return {'ticketsAdded': 1};
      },
    );
    for (var day = 27; day < 30; day++) {
      expect(ready, findsOneWidget, reason: 'day $day');
      for (final message in [
        ja.homeDailySuccess(1),
        ja.homeDailyAlreadyClaimed,
      ]) {
        await tester.tap(find.text(ja.homeDailyMissions));
        await settle(tester);
        expect(find.text(message), findsOneWidget, reason: 'day $day');
        expect(ready, findsNothing, reason: 'day $day');
        await tester.pump(const Duration(seconds: 10));
      }
      expect(claims, day - 26);
      await waitUntil(tester, japan(day + 1, 0));
    }
    await closeApp(tester);
  });

  for (final (name, account, shown) in [
    ('waiting', <String, dynamic>{}, findsOneWidget),
    ('claimed', claimed(japan(27, 8)), findsNothing),
  ]) {
    testWidgets("today's is $name: nothing changes on coming back", (
      tester,
    ) async {
      final server = ServerAccount(account);
      await open(tester, japan(27, 12), server);
      leave(tester);
      clock.sleepUntil(japan(27, 21));
      comeBack(tester);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(ready, shown, reason: 'frame $i');
      }
      expect(server.reads, 1);

      // Midnight comes in time, though the phone slept for hours.
      await waitUntil(tester, japan(27, 23, 59, 59));
      expect(ready, shown);
      await waitUntil(tester, japan(28, 0));
      expect(ready, findsOneWidget);
      await closeApp(tester);
    });
  }
}
