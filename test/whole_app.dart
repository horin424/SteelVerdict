// The whole app on a phone of any size, for tests that look at its real
// screens. The player's account and saved data, the store and the server are
// stand-ins.
import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:strategy_game/app.dart';
import 'package:strategy_game/core/router/router_provider.dart';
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
import 'package:strategy_game/services/purchase/iap_purchase_service.dart';
import 'package:strategy_game/services/remote_config/remote_config_service.dart';
import 'package:strategy_game/services/sound/sound_service.dart';
import 'package:strategy_game/services/sound/sound_service_provider.dart';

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

/// What is saved on the phone: one race (or none), one battle and [strategies].
class _Saved extends HiveStorageService {
  _Saved({
    required this.hasRace,
    required this.strategies,
    required this.deleted,
  });
  final bool hasRace;
  final Map<String, String> strategies;
  final List<String> deleted;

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
          raceName: '黄昏の山脈を守る鋼鉄の誓約騎士団連合',
          overview: '山岳に住む鍛冶の民。守りを固め、相手の疲れを待って反撃する。',
          worldviewKey: worldviewKey,
          stats: const {
            'strength': 5,
            'intellect': 5,
            'skill': 5,
            'magic': 5,
            'art': 5,
            'life': 5,
          },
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
  @override
  List<MapEntry<String, String>> getStrategies() => strategies.entries.toList();
  @override
  Future<void> clearAll() async => deleted.add('all saved data');
  @override
  Future<void> deleteRace(String worldviewKey) async =>
      deleted.add('race of $worldviewKey');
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

/// Loads the app's own fonts, so that its lines break where they do on a phone.
Future<void> loadAppFonts() async {
  final families = json.decode(
    await rootBundle.loadString('FontManifest.json'),
  );
  for (final {'family': family as String, 'fonts': fonts} in families) {
    final loader = FontLoader(family);
    for (final {'asset': asset as String} in fonts) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

/// Starts the app on a phone of [size] and opens the pages of [path] one after
/// another. [account] is what the server has about the player. What the app
/// deletes is noted in [deleted].
Future<void> openApp(
  WidgetTester tester,
  List<String> path, {
  Size size = const Size(390, 844),
  String lang = 'ja',
  bool signedIn = true,
  bool hasRace = true,
  Map<String, dynamic> account = const {},
  Map<String, String> strategies = const {},
  List<String>? deleted,
}) async {
  deleted ??= [];
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  holdPhone(tester, size);
  final user = UserModel.fromJson({'uid': 'u1', 'ticketCount': 3, ...account});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(
          _Auth(signedIn ? _Guest() : null),
        ),
        currentUserModelProvider.overrideWith((ref) async => user),
        hiveStorageServiceProvider.overrideWithValue(
          _Saved(hasRace: hasRace, strategies: strategies, deleted: deleted),
        ),
        deleteAccountCallProvider.overrideWithValue(
          () async => deleted!.add('account'),
        ),
        remoteConfigServiceProvider.overrideWithValue(_Remote()),
        gameConfigSourceProvider.overrideWithValue(
          () => Stream.value(GameConfigModel.defaults()),
        ),
        localeProvider.overrideWith((ref) => Locale(lang)),
        purchaseServiceProvider.overrideWithValue(null),
        productsProvider.overrideWith(
          (ref) async => [
            ProductDetails(
              id: ProductIds.scenarioPack1,
              title: '',
              description: '',
              price: '¥480',
              rawPrice: 480,
              currencyCode: 'JPY',
            ),
          ],
        ),
        analyticsServiceProvider.overrideWithValue(_Analytics()),
        soundServiceProvider.overrideWithValue(_Silence()),
      ],
      child: const App(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  final router = ProviderScope.containerOf(
    tester.element(find.byType(App)),
  ).read(routerProvider);
  router.go(path.first);
  await settle(tester);
  for (final page in path.skip(1)) {
    router.push<void>(page);
    await settle(tester);
  }
}

/// Lets everything move into place. (Not pumpAndSettle: some screens have an
/// animation without an end.)
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Closes the app and lets the waits of its first screen run out.
Future<void> closeApp(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 12));
}

/// Makes the screen a phone of [size] with its keyboard closed. Phones longer
/// than 800 points have a notch and a home indicator.
void holdPhone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.viewInsets = FakeViewPadding.zero;
  final notch = max(size.width, size.height) > 800;
  tester.view.padding = size.width > size.height
      ? FakeViewPadding(
          left: notch ? 59 : 0,
          right: notch ? 59 : 0,
          bottom: notch ? 21 : 0,
        )
      : FakeViewPadding(top: notch ? 59 : 20, bottom: notch ? 34 : 0);
}

/// Slides the keyboard in as a phone does, a little in every frame.
Future<void> openKeyboard(WidgetTester tester) async {
  final size = tester.view.physicalSize;
  final height = size.width > size.height
      ? 209.0
      : size.height > 800
      ? 336.0
      : 260.0;
  final notch = tester.view.padding;
  tester.view.padding = FakeViewPadding(
    left: notch.left,
    top: notch.top,
    right: notch.right,
  );
  for (var i = 1; i <= 15; i++) {
    tester.view.viewInsets = FakeViewPadding(bottom: height * i / 15);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await tester.pump(const Duration(milliseconds: 300));
}

/// Fails when a part of [widget] is cut off, covered or under the keyboard.
/// (Its lower left corner is not looked at: a text cursor's handle lies there.)
void expectInSight(WidgetTester tester, Finder widget, String where) {
  final screen = tester.view.physicalSize;
  final free = Rect.fromLTRB(
    0,
    0,
    screen.width,
    screen.height - tester.view.viewInsets.bottom,
  );
  final target = tester.renderObject(widget);
  final box = tester.getRect(widget).deflate(2);
  for (final point in [
    box.topLeft,
    box.topRight,
    box.center,
    box.bottomCenter,
    box.bottomRight,
  ]) {
    final seen =
        free.contains(point) &&
        tester
            .hitTestOnBinding(point)
            .path
            .any((entry) => entry.target == target);
    expect(seen, isTrue, reason: '$where: $widget is cut off at $point');
  }
}
