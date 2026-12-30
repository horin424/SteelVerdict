// The whole app on a phone of any size, for tests that look at its real
// screens. The player's account and saved data, the store and the server are
// stand-ins.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:strategy_game/app.dart';
import 'package:strategy_game/core/router/router_provider.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/home/home_providers.dart';
import 'package:strategy_game/features/settings/settings_providers.dart';
import 'package:strategy_game/features/shop/shop_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/features/world_setting/world_setting_providers.dart';
import 'package:strategy_game/models/battle_record_model.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/race_model.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/models/war_history_model.dart';
import 'package:strategy_game/services/analytics/analytics_service.dart';
import 'package:strategy_game/services/auth/auth_service.dart';
import 'package:strategy_game/services/firestore/firestore_service.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';
import 'package:strategy_game/services/purchase/iap_purchase_service.dart';
import 'package:strategy_game/services/purchase/purchase_service.dart';
import 'package:strategy_game/services/remote_config/remote_config_service.dart';
import 'package:strategy_game/services/sound/sound_service.dart';
import 'package:strategy_game/services/sound/sound_service_provider.dart';

class _Player implements User {
  _Player({required this.isAnonymous});
  @override
  final bool isAnonymous;
  @override
  String get uid => 'u1';
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Auth implements AuthService {
  _Auth(this.currentUser);
  @override
  final User? currentUser;
  @override
  bool get isAnonymous => currentUser?.isAnonymous ?? false;
  @override
  Stream<User?> get authStateChanges => Stream.value(currentUser);
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// What the server has about the player, as a phone sees it through Firestore.
/// A test may [change] it while the app runs, as the server does, and take the
/// phone's [connection] away: the phone goes on with what it saw last then. An
/// answer takes until [arrives].
class ServerAccount implements FirestoreService {
  ServerAccount([Map<String, dynamic>? data = const {}, this.arrives])
    : _server = data,
      _phone = data;
  Map<String, dynamic>? _server;
  Map<String, dynamic>? _phone;
  Future<void>? arrives;
  final _listeners = <StreamController<UserModel?>, String>{};
  bool _connection = true;

  /// How often the app has read the account.
  int reads = 0;

  /// Whose accounts the app listens to.
  List<String> get heard => [..._listeners.values];

  /// Null: there is no account, not yet or no more.
  void change(Map<String, dynamic>? data) {
    _server = data;
    _tell();
  }

  /// A phone that has a connection again hears what it missed.
  set connection(bool connection) {
    _connection = connection;
    _tell();
  }

  /// The server doesn't let the phone listen any longer.
  void refuse() => _listeners.keys.toList().forEach(
    (listener) => listener.addError(StateError('permission-denied')),
  );

  void _tell() {
    if (!_connection || identical(_phone, _server)) return;
    _phone = _server;
    _listeners.forEach((listener, uid) => listener.add(_user(uid)));
  }

  UserModel? _user(String uid) => _phone == null
      ? null
      : UserModel.fromJson({'uid': uid, 'ticketCount': 3, ..._phone!});

  @override
  Future<UserModel?> getUserData(String uid) async {
    reads++;
    await arrives;
    return _user(uid);
  }

  @override
  Stream<UserModel?> watchUser(String uid) {
    final listener = StreamController<UserModel?>();
    listener
      ..onListen = () async {
        await arrives;
        if (!listener.hasListener) return;
        _listeners[listener] = uid;
        listener.add(_user(uid));
      }
      ..onCancel = () => _listeners.remove(listener);
    return listener.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

/// The player's race: about as long as a name may be.
const raceName = '黄昏の山脈を守る鋼鉄の誓約騎士団連合';
const raceOverview = '山岳に住む鍛冶の民。守りを固め、相手の疲れを待って反撃する。';

/// What is saved on the phone: one race (or none), the chosen [world], three
/// battles, a [chronicle] of the first one (or none) and [strategies].
class _Saved extends HiveStorageService {
  _Saved({
    required this.hasRace,
    required this.world,
    required this.chronicle,
    required this.strategies,
    required this.deleted,
  });
  final bool hasRace;
  final String? world;
  final String? chronicle;
  final Map<String, String> strategies;
  final List<String> deleted;

  @override
  Future<void> initialize() async {}
  @override
  Future<int> adoptUnownedData(String uid) async => 0;
  @override
  dynamic getSetting(String key, {dynamic defaultValue}) =>
      key == kSelectedWorldviewSetting ? world : defaultValue;
  @override
  Future<void> saveSetting(String key, dynamic value) async {}
  @override
  RaceModel? getRace(String worldviewKey) => hasRace
      ? RaceModel(
          id: 'r1',
          raceName: raceName,
          overview: raceOverview,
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
    // The longest line in the list: 「テーブルトップ」 with a date.
    BattleRecordModel(
      id: 'b2',
      scenarioId: 'scenario_003',
      gameMode: 'tabletop',
      playerStrategy: '谷の入口をふさぐ',
      aiReport: '谷は日が沈む前に落ちた。',
      playerStats: const {'strength': 5},
      outcome: 'draw',
      createdAt: DateTime.now().subtract(const Duration(days: 23)),
      isFavorite: true,
      scenarioTitle: 'ドラゴン谷の強襲',
      worldviewKey: '1830_fantasy',
      winRate: 63,
    ),
    BattleRecordModel(
      id: 'b3',
      scenarioId: 'history_001',
      gameMode: 'history_puzzle',
      playerStrategy: '峠道をふさぐ',
      aiReport: '最後の一人まで峠を守った。',
      playerStats: const {'strength': 5},
      outcome: 'loss',
      createdAt: DateTime.now().subtract(const Duration(days: 40)),
      isFavorite: false,
      scenarioTitle: 'The Last Stand',
      worldviewKey: '1830_fantasy',
    ),
  ];
  @override
  List<WarHistoryModel> getWarHistories() => [
    if (chronicle != null)
      WarHistoryModel(
        id: 'w1',
        sourceRecordId: 'b1',
        longNarrative: chronicle!,
        createdAt: DateTime.now(),
        sharedToX: false,
        title: '尾根の夜明け',
      ),
  ];
  @override
  List<MapEntry<String, String>> getStrategies() => strategies.entries.toList();
  @override
  Future<void> saveStrategy(String name, String text) async =>
      strategies[name] = text;
  @override
  Future<void> deleteStrategy(String name) async => strategies.remove(name);
  @override
  Future<void> clearAll() async => deleted.add('all saved data');
  @override
  Future<void> deleteRace(String worldviewKey) async =>
      deleted.add('race of $worldviewKey');
}

/// What the store asks for each product.
final storePrices = [
  for (final (id, price) in const [
    (ProductIds.sub500Monthly, '¥500'),
    (ProductIds.sub1000Monthly, '¥1,000'),
    (ProductIds.sub3000Monthly, '¥3,000'),
    (ProductIds.tickets10, '¥240'),
    (ProductIds.tickets30, '¥600'),
    (ProductIds.scenarioPack1, '¥480'),
  ])
    ProductDetails(
      id: id,
      title: '',
      description: '',
      price: price,
      rawPrice: 1,
      currencyCode: 'JPY',
    ),
];

class _Store implements PurchaseService {
  _Store(this.answer);
  final Future<List<ProductDetails>> Function() answer;
  @override
  Stream<PurchaseOutcome> get outcomes => const Stream.empty();
  @override
  Future<List<ProductDetails>> getProducts() => answer();
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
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
    // The font of the headings has no Japanese letters, a phone takes them from
    // a font of its own. Here the app's Japanese font does that: google_fonts
    // loads each weight under another name and falls back to this one.
    final files = family == 'CinzelDecorative'
        ? ['assets/fonts/NotoSerifJP-Bold.ttf']
        : [for (final {'asset': asset as String} in fonts) asset];
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(rootBundle.load(file));
    }
    await loader.load();
  }
}

/// Starts the app on a phone of [size] and opens the pages of [path] one after
/// another. The player is a guest or has an [email] account. [account] is what
/// the server has about the player: it is read again whenever the app asks, and
/// the first time once [accountArrives]. A test that changes it later brings its
/// own [server]. [store] answers with the prices, [claimDaily] is the server's
/// answer to the daily ticket. [world] is the world the player chose last time,
/// [chronicle] the text of a chronicle of the first battle. What the app deletes
/// is noted in [deleted]. A test can bring [more] stand-ins.
Future<void> openApp(
  WidgetTester tester,
  List<String> path, {
  Size size = const Size(390, 844),
  String lang = 'ja',
  bool signedIn = true,
  bool email = false,
  bool hasRace = true,
  String? world,
  String? chronicle,
  Map<String, dynamic> account = const {},
  Future<void>? accountArrives,
  ServerAccount? server,
  Map<String, String> strategies = const {},
  Future<List<ProductDetails>> Function()? store,
  Future<Map<String, dynamic>> Function()? claimDaily,
  List<String>? deleted,
  GameConfigModel? config,
  List<Override> more = const [],
}) async {
  deleted ??= [];
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  holdPhone(tester, size);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authServiceProvider.overrideWithValue(
          _Auth(signedIn ? _Player(isAnonymous: !email) : null),
        ),
        firestoreServiceProvider.overrideWithValue(
          server ?? ServerAccount(account, accountArrives),
        ),
        hiveStorageServiceProvider.overrideWithValue(
          _Saved(
            hasRace: hasRace,
            world: world,
            chronicle: chronicle,
            strategies: strategies,
            deleted: deleted,
          ),
        ),
        deleteAccountCallProvider.overrideWithValue(
          () async => deleted!.add('account'),
        ),
        remoteConfigServiceProvider.overrideWithValue(_Remote()),
        gameConfigSourceProvider.overrideWithValue(
          () => Stream.value(config ?? GameConfigModel.defaults()),
        ),
        localeProvider.overrideWith((ref) => Locale(lang)),
        purchaseServiceProvider.overrideWithValue(
          _Store(store ?? () async => storePrices),
        ),
        claimDailyCallProvider.overrideWithValue(
          claimDaily ?? () async => const {'ticketsAdded': 1},
        ),
        analyticsServiceProvider.overrideWithValue(_Analytics()),
        soundServiceProvider.overrideWithValue(_Silence()),
        ...more,
      ],
      child: const App(),
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
  _router(tester).go(path.first);
  await settle(tester);
  for (final page in path.skip(1)) {
    await openPage(tester, page);
  }
}

GoRouter _router(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(App)),
).read(routerProvider);

/// A game with a scenario for every type of battle, as the server has it. (What
/// the app knows before that arrives has only standard ones.) [tickets] is what
/// the battles cost.
GameConfigModel gameWithEveryType({
  Map<String, int> tickets = const {
    'practice': 0,
    'normal': 1,
    'epic': 3,
    'boss': 5,
    'claude': 3,
  },
}) => GameConfigModel.fromJson({
  'scenarios': {
    for (final type in ['standard', 'boss', 'history'])
      '${type}_001': {
        'title': 'A $type battle',
        'worldviewKey': '1830_fantasy',
        'battleType': type,
        'difficulty': 1,
        'isFree': true,
        'isUnlocked': true,
      },
  },
  'ticketCosts': tickets,
});

/// What the page with the result of a battle is opened with.
const battleWon = {
  'reportText': 'The ridge held until dawn.',
  'outcome': 'win',
  'shortSummary': 'The ridge held.',
  'scenarioId': 'scenario_001',
  'gameMode': 'normal',
  'strategy': 'Hold the ridge.',
};

/// Opens [page] on top of the page in sight.
Future<void> openPage(WidgetTester tester, String page, {Object? extra}) async {
  _router(tester).push<void>(page, extra: extra);
  await settle(tester);
}

/// Another app comes in front of the game, or the phone is locked.
void leave(WidgetTester tester) => const [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
].forEach(tester.binding.handleAppLifecycleStateChanged);

/// The game is in front again.
void comeBack(WidgetTester tester) => const [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
].forEach(tester.binding.handleAppLifecycleStateChanged);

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

const phones = {
  'iPhone SE of 2016': Size(320, 568),
  'iPhone SE': Size(375, 667),
  'iPhone': Size(390, 844),
  'iPhone SE of 2016 held sideways': Size(568, 320),
  'iPhone SE held sideways': Size(667, 375),
  'iPhone held sideways': Size(844, 390),
};

/// Shows what is open on every phone, with normal and larger text, and calls
/// [look] there. Nothing on the screen may run past the edge of its place.
Future<void> onEveryPhone(
  WidgetTester tester,
  Future<void> Function(String where) look,
) async {
  final report = FlutterError.onError!;
  FlutterError.onError = (details) {
    // Flutter reports a row only once. [expectNoOverflow] sees it every time.
    if (!'${details.exception}'.contains(' overflowed by ')) report(details);
  };
  try {
    for (final MapEntry(key: phone, value: size) in phones.entries) {
      for (final text in [1.0, 1.3]) {
        final where = '$phone, text x $text';
        tester.platformDispatcher.textScaleFactorTestValue = text;
        holdPhone(tester, size);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expectNoOverflow(tester, where);
        await look(where);
        expectNoOverflow(tester, where);
      }
    }
  } finally {
    FlutterError.onError = report;
  }
}

/// Fails when a row or a column on the screen needs more room than it has.
void expectNoOverflow(WidgetTester tester, String where) {
  final tooBig = <String>[];
  void check(RenderObject object) {
    if (object.toStringShort().contains('OVERFLOWING')) {
      tooBig.add(_textsIn(object));
    } else {
      object.visitChildren(check);
    }
  }

  check(tester.renderObject(find.byType(App)));
  expect(tooBig, isEmpty, reason: '$where: runs past the edge of its place');
}

/// Fails when a text on the screen ends in "…". Allowed are descriptions, the
/// examples in the big field and what the player wrote about their race.
void expectNothingCut(WidgetTester tester, String where) {
  const mayBeCut = {
    'ExpandableDescription',
    '_WorldviewDescription',
    'StatAllocatorTile',
    'StrategyInputField',
  };
  final cut = <String>[];
  for (final element in find.byType(RichText).evaluate()) {
    if (!(element.renderObject! as RenderParagraph).didExceedMaxLines) continue;
    final text = (element.widget as RichText).text.toPlainText();
    var allowed = text == raceName || text == raceOverview;
    element.visitAncestorElements((above) {
      allowed |= mayBeCut.contains('${above.widget.runtimeType}');
      return !allowed;
    });
    if (!allowed) cut.add(text);
  }
  expect(cut, isEmpty, reason: '$where: ends in "…"');
}

/// Fails when [text] is cut, goes on in a second line or is too small to read.
void expectOneLine(WidgetTester tester, String text, String where) {
  final found = find.text(text);
  for (var i = 0; i < found.evaluate().length; i++) {
    final paragraph = tester.renderObject<RenderParagraph>(found.at(i));
    expect(
      paragraph.size.width,
      greaterThan(paragraph.getMaxIntrinsicWidth(double.infinity) - 0.1),
      reason: '$where: "$text" is not in one line',
    );
    final shrunk = tester.getSize(found.at(i)).height == 0
        ? 0
        : tester.getRect(found.at(i)).height / paragraph.size.height;
    expect(
      paragraph.textScaler.scale(paragraph.text.style!.fontSize!) * shrunk,
      greaterThan(9.99),
      reason: '$where: "$text" is too small',
    );
  }
}

String _textsIn(RenderObject object) {
  final texts = <String>[];
  void collect(RenderObject object) {
    if (object is RenderParagraph) texts.add(object.text.toPlainText());
    object.visitChildren(collect);
  }

  collect(object);
  return texts.join(' ');
}

/// Scrolls the page from its top to its end and calls [look] on the way. (A
/// list builds only what is near the screen.)
Future<void> scrollThrough(WidgetTester tester, void Function() look) async {
  ScrollPosition? page;
  var largest = 0.0;
  for (final element in find.byType(Scrollable).hitTestable().evaluate()) {
    final position = (element as StatefulElement).state as ScrollableState;
    final area = element.size!.width * element.size!.height;
    if (position.position.axis == Axis.vertical && area > largest) {
      page = position.position;
      largest = area;
    }
  }
  if (page == null) return look();
  page.jumpTo(0);
  await tester.pump();
  look();
  while (page.pixels < page.maxScrollExtent) {
    page.jumpTo(
      min(page.pixels + page.viewportDimension * 0.8, page.maxScrollExtent),
    );
    await tester.pump();
    look();
  }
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
