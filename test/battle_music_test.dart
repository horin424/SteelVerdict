// The home music comes back when a battle is left, whichever way: with Back,
// or after the battle with the Home icon or 「もう一度」. The real battle and
// result screens run here in routes built like the app's (app_router.dart).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/battle/screens/battle_result_screen.dart';
import 'package:strategy_game/features/battle/screens/battle_screen.dart';
import 'package:strategy_game/features/scenario_selection/scenario_providers.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/sound/sound_service.dart';
import 'package:strategy_game/services/sound/sound_service_provider.dart';

const _home = 'bgm_home.mp3';
const _battle = 'bgm_battle.mp3';

void main() {
  late _Speaker speaker;
  late GoRouter router;

  Future<void> settle(WidgetTester tester) async {
    // Not pumpAndSettle: the battle screen has an animation without an end.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Home, then the battle type list, then a battle: like the big play button.
  Future<void> openBattle(WidgetTester tester) async {
    speaker = _Speaker();
    router = GoRouter(
      initialLocation: RouteNames.home,
      routes: [
        GoRoute(
          path: RouteNames.battleType,
          builder: (_, _) => const Scaffold(body: Text('battle types')),
        ),
        GoRoute(
          path: '${RouteNames.battle}/:scenarioId/:gameMode',
          builder: (_, state) => BattleScreen(
            scenarioId: state.pathParameters['scenarioId']!,
            gameMode: state.pathParameters['gameMode']!,
          ),
        ),
        GoRoute(
          path: RouteNames.battleResult,
          builder: (_, state) => BattleResultScreen(
            resultData: state.extra as Map<String, dynamic>?,
          ),
        ),
        ShellRoute(
          builder: (_, _, child) => Scaffold(body: child),
          routes: [
            GoRoute(
              path: RouteNames.home,
              pageBuilder: (_, _) => const NoTransitionPage(child: _Home()),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(speaker),
          currentRaceProvider.overrideWithValue(null),
          scenariosProvider.overrideWithValue(const []),
          gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      ),
    );
    await settle(tester);
    expect(speaker.music, _home);

    router.push(RouteNames.battleType);
    await settle(tester);
    router.push('${RouteNames.battle}/s1/normal');
    await settle(tester);
    expect(speaker.music, _battle);
  }

  Future<void> winBattle(WidgetTester tester) async {
    router.push(
      RouteNames.battleResult,
      extra: <String, dynamic>{
        'reportText': '敵は退いた。',
        'outcome': 'win',
        'shortSummary': '勝利',
        'gameMode': 'normal',
        'scenarioId': 's1',
      },
    );
    await settle(tester);
    expect(speaker.music, isNull);
    expect(speaker.effect, 'victory');
  }

  void expectHomeMusicOnly(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    expect(find.byType(BattleScreen, skipOffstage: false), findsNothing);
    expect(speaker.music, _home);
    expect(speaker.effect, isNull, reason: 'no victory sound over the music');
  }

  testWidgets('Back from the battle screen', (tester) async {
    await openBattle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);

    expect(find.text('battle types'), findsOneWidget);
    expectHomeMusicOnly(tester);
  });

  testWidgets('after a battle: the Home icon', (tester) async {
    await openBattle(tester);
    await winBattle(tester);
    await tester.tap(find.byIcon(Icons.home));
    await settle(tester);

    expect(find.byType(_Home), findsOneWidget);
    expectHomeMusicOnly(tester);
  });

  testWidgets('after a battle: もう一度', (tester) async {
    await openBattle(tester);
    await winBattle(tester);
    await tester.ensureVisible(find.byIcon(Icons.replay));
    await tester.tap(find.byIcon(Icons.replay));
    await settle(tester);

    expect(find.text('battle types'), findsOneWidget);
    expectHomeMusicOnly(tester);
  });

  testWidgets('Back from the result, then Back from the battle', (
    tester,
  ) async {
    await openBattle(tester);
    await winBattle(tester);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(BattleScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);

    expectHomeMusicOnly(tester);
  });
}

/// Starts its music the way the app's Home does (home_screen.dart).
class _Home extends ConsumerStatefulWidget {
  const _Home();

  @override
  ConsumerState<_Home> createState() => _HomeState();
}

class _HomeState extends ConsumerState<_Home> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(soundServiceProvider).playBgm(_home);
    });
  }

  @override
  Widget build(BuildContext context) => const Text('home');
}

/// What the player hears right now.
class _Speaker implements SoundService {
  String? music;
  String? effect;

  @override
  Future<void> playBgm(String filename) async => music = filename;

  @override
  Future<void> stopBgm() async => music = null;

  @override
  Future<void> playVictory() async => effect = 'victory';

  @override
  Future<void> stopSfx() async => effect = null;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
