// Labels a player has to read, on the real screens: each needs a contrast of
// at least 4.5 to what is behind it (WCAG 2, level AA, small texts). Many had
// 1.2 to 2.5: dark brown on navy, dark red on navy, green on blue.
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:strategy_game/app.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/router/router_provider.dart';
import 'package:strategy_game/core/theme/app_colors.dart';
import 'package:strategy_game/core/theme/app_text_styles.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/home/home_providers.dart';
import 'package:strategy_game/features/settings/settings_providers.dart';
import 'package:strategy_game/features/shop/shop_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/models/battle_record_model.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/race_model.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/models/war_history_model.dart';
import 'package:strategy_game/services/analytics/analytics_service.dart';
import 'package:strategy_game/services/auth/auth_service.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';
import 'package:strategy_game/services/remote_config/remote_config_service.dart';
import 'package:strategy_game/services/sound/sound_service.dart';
import 'package:strategy_game/services/sound/sound_service_provider.dart';
import 'contrast.dart';

class _Guest implements User {
  @override
  String get uid => 'u1';
  @override
  bool get isAnonymous => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Auth implements AuthService {
  _Auth(this.currentUser);
  @override
  final User? currentUser;
  @override
  bool get isAnonymous => true;
  @override
  Stream<User?> get authStateChanges => Stream.value(currentUser);
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// A phone with one race and one battle on it.
class _Phone extends HiveStorageService {
  _Phone({required this.hasRace});
  final bool hasRace;

  @override
  Future<void> initialize() async {}
  @override
  Future<int> adoptUnownedData(String uid) async => 0;
  @override
  dynamic getSetting(String key, {dynamic defaultValue}) => defaultValue;
  @override
  Future<void> saveSetting(String key, dynamic value) async {}
  @override
  RaceModel? getRace(String worldviewKey) => hasRace
      ? RaceModel(
          id: 'r1',
          raceName: '鉄の軍団',
          worldviewKey: worldviewKey,
          stats: const {'strength': 5},
          createdAt: DateTime.now(),
        )
      : null;
  @override
  List<BattleRecordModel> getBattleRecords() => [
    BattleRecordModel(
      id: 'b1',
      scenarioId: 'scenario_001',
      gameMode: 'normal',
      playerStrategy: '高地に弓兵を置く',
      aiReport: '夜明けまで尾根を守り抜いた。',
      playerStats: const {'strength': 5},
      outcome: 'win',
      createdAt: DateTime.now(),
      isFavorite: false,
      scenarioTitle: '国境の小競り合い',
      worldviewKey: '1830_fantasy',
    ),
  ];
  @override
  List<WarHistoryModel> getWarHistories() => const [];
}

class _Remote implements RemoteConfigService {
  @override
  bool get isMaintenanceMode => false;
  @override
  String get minAppVersion => '';
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Analytics implements AnalyticsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _Silence implements SoundService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// Starts the app in Japanese and opens the pages of [path] one after another.
/// The screen is long enough to show a whole page.
Future<void> open(
  WidgetTester tester,
  List<String> path, {
  bool signedIn = true,
  bool hasRace = true,
}) async {
  tester.view.physicalSize = const Size(390, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(
          _Auth(signedIn ? _Guest() : null),
        ),
        currentUserModelProvider.overrideWith(
          (ref) async => UserModel.empty('u1'),
        ),
        hiveStorageServiceProvider.overrideWithValue(_Phone(hasRace: hasRace)),
        remoteConfigServiceProvider.overrideWithValue(_Remote()),
        gameConfigSourceProvider.overrideWithValue(
          () => Stream.value(GameConfigModel.defaults()),
        ),
        localeProvider.overrideWith((ref) => const Locale('ja')),
        purchaseServiceProvider.overrideWithValue(null),
        productsProvider.overrideWith((ref) async => const []),
        analyticsServiceProvider.overrideWithValue(_Analytics()),
        soundServiceProvider.overrideWithValue(_Silence()),
      ],
      child: const App(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  final GoRouter router = ProviderScope.containerOf(
    tester.element(find.byType(App)),
  ).read(routerProvider);
  router.go(path.first);
  await _settle(tester);
  for (final page in path.skip(1)) {
    router.push<void>(page);
    await _settle(tester);
  }
}

Future<void> _settle(WidgetTester tester) async {
  // Not pumpAndSettle: some screens have an animation without an end.
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Closes the app and lets the waits of its first screen run out.
Future<void> close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 12));
}

void main() {
  test('the smallest text style can be read on every dark background', () {
    for (final behind in [
      AppColors.darkBackground,
      AppColors.deepNavy,
      AppColors.navyMid,
      AppColors.cardBackground,
    ]) {
      expect(
        contrast(AppTextStyles.labelSmall.color!, behind),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  const race = '生の肉体的な力と戦闘能力';
  for (final (name, path, texts, signedIn, hasRace) in const [
    ('sign-in', [RouteNames.auth], ['旅を続けるにはサインイン', 'または'], false, false),
    (
      'home, and the bar below',
      [RouteNames.home],
      ['受取可', '1830年 ファンタジーワールド', 'ゲーム', 'プロフィール'],
      true,
      true,
    ),
    (
      'profile',
      [RouteNames.settings],
      ['ショップ', 'アカウント', '種族', '設定', 'サポート', 'Steel Verdict v1.0.0'],
      true,
      true,
    ),
    (
      'race creation',
      [RouteNames.home, RouteNames.raceCreation],
      [race, '0/20', '0/200'],
      true,
      false,
    ),
    (
      'locked scenarios',
      [RouteNames.home, '${RouteNames.scenarios}/standard'],
      ['鉄の砦の包囲戦', '対: 帝国の守備隊', '大尉', 'ドラゴン谷の強襲', '対: ドラゴン教団軍', '覇王'],
      true,
      true,
    ),
    (
      'battle modes',
      [RouteNames.home, '${RouteNames.gameModeSelection}/scenario_001'],
      ['AIモデル', '世界設定', 'エピック', '司令官サブスクリプション以上が必要'],
      true,
      true,
    ),
    (
      'battle',
      [RouteNames.home, '${RouteNames.battle}/scenario_001/normal'],
      ['敵: 盗賊の大群', 'モード: ノーマル', '力', '0 / 2000'],
      true,
      true,
    ),
    (
      'history',
      [RouteNames.home, RouteNames.warHistory],
      ['ノーマル', 'たった今', 'お気に入り'],
      true,
      true,
    ),
  ]) {
    testWidgets(name, (tester) async {
      await open(tester, path, signedIn: signedIn, hasRace: hasRace);
      final faint = <String, String>{};
      for (final text in texts) {
        final labels = find.text(text);
        expect(labels, findsWidgets, reason: text);
        for (final label in labels.evaluate().toList()) {
          final measured = await contrastOnScreen(tester, label);
          if (measured < 4.5) faint[text] = measured.toStringAsFixed(1);
        }
      }
      expect(faint, isEmpty);
      await close(tester);
    });
  }
}
