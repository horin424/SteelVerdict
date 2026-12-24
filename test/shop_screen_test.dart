// The shop shows the store's prices, can't sell what the store didn't return,
// and links the Terms of Use, the Privacy Policy and subscription management.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_purchase/in_app_purchase.dart';
import 'package:strategy_game/app.dart' show appScaffoldMessengerKey;
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_colors.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/shop/screens/shop_screen.dart';
import 'package:strategy_game/features/shop/shop_providers.dart';
import 'package:strategy_game/features/shop/widgets/one_time_purchase_tile.dart';
import 'package:strategy_game/models/user_model.dart';
import 'package:strategy_game/services/purchase/iap_purchase_service.dart';
import 'contrast.dart';
import 'purchase_service_test.dart' show FakeServer, FakeStore, noPurchase, purchase;

ProductDetails product(String id, String price) => ProductDetails(
    id: id, title: id, description: '', price: price, rawPrice: 0, currencyCode: 'JPY');

/// The shop of a player on the General plan, buying from [store].
Future<void> pumpGeneralsShop(WidgetTester tester, FakeStore store, Locale locale) async {
  final server = FakeServer()
    ..answer = (_) => {'status': 'granted', 'granted': 'subscription', 'tier': 'sub1000'};
  await tester.pumpWidget(ProviderScope(
    overrides: [
      purchaseServiceProvider.overrideWith((ref) {
        final service = IapPurchaseService(uid: 'u', store: store, validate: server.call);
        service.initialize();
        ref.onDispose(service.dispose);
        return service;
      }),
      currentUserModelProvider.overrideWith((ref) async =>
          UserModel.empty('u').copyWith(subscriptionTier: SubscriptionTier.sub1000)),
    ],
    child: MaterialApp(
      scaffoldMessengerKey: appScaffoldMessengerKey,
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const ShopScreen(),
    ),
  ));
  await tester.pumpAndSettle();
}

/// The Subscribe buttons that can be pressed: Commander and Warlord.
final subscribeButtons =
    find.byWidgetPredicate((w) => w is ElevatedButton && w.onPressed != null);

void main() {
  testWidgets('store prices; what the store lacks is disabled; legal links', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        productsProvider.overrideWith((ref) async => [
              product(ProductIds.sub1000Monthly, '￥1,000'),
              product(ProductIds.tickets10, '￥240'),
            ]),
        currentUserModelProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(
        locale: Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ShopScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('￥1,000/月'), findsOneWidget);
    expect(find.text('￥240'), findsOneWidget);
    expect(find.text('¥500/月'), findsNothing, reason: 'no hard-coded prices any more');
    // Commander and Warlord, the 30-ticket pack and the scenario pack: no price.
    expect(find.text('—'), findsNWidgets(4));

    final enabledPlanButtons = find.byWidgetPredicate((w) => w is ElevatedButton && w.onPressed != null);
    expect(enabledPlanButtons, findsOneWidget, reason: 'only General was returned by the store');
    final enabledTiles = find.descendant(
      of: find.byType(OneTimePurchaseTile),
      matching: find.byWidgetPredicate((w) => w is InkWell && w.onTap != null),
    );
    expect(enabledTiles, findsOneWidget, reason: 'only the 10-ticket pack was returned');

    expect(find.text('利用規約'), findsOneWidget);
    expect(find.text('プライバシーポリシー'), findsOneWidget);
    expect(find.text('サブスクリプションの管理'), findsOneWidget);
  });

  testWidgets('the tickets per day on the plan cards can be read', (tester) async {
    await pumpGeneralsShop(tester, FakeStore(), const Locale('ja'));
    for (final tickets in ['10 チケット/日', '15 チケット/日', '50 チケット/日']) {
      final style = tester.widget<Text>(find.text(tickets)).style!;
      expect(contrast(style.color!, AppColors.cardBackground), greaterThanOrEqualTo(4.5));
      expect(style.fontSize, greaterThanOrEqualTo(12));
    }
  });

  for (final (locale, line) in const [
    (Locale('ja'), 'サブスクリプションはキャンセルしない限り自動更新されます。価格は地域によって異なります。'),
    (Locale('en'), 'Subscriptions auto-renew unless cancelled. Prices vary by region.'),
  ]) {
    testWidgets('the line about automatic renewal can be read ($locale)', (tester) async {
      await pumpGeneralsShop(tester, FakeStore(), locale);
      final style = tester.widget<Text>(find.text(line)).style!;
      final behind = tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor!;
      expect(contrast(style.color!, behind), greaterThanOrEqualTo(4.5));
      expect(style.fontSize, greaterThanOrEqualTo(12));
    });
  }

  testWidgets('plan perks are what the game gives', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        productsProvider.overrideWith((ref) async => [
              product(ProductIds.sub500Monthly, '￥500'),
              product(ProductIds.sub1000Monthly, '￥1,000'),
              product(ProductIds.sub3000Monthly, '￥3,000'),
            ]),
        currentUserModelProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(
        locale: Locale('ja'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: ShopScreen(),
      ),
    ));
    await tester.pumpAndSettle();

    // Daily tickets as claimDailyReward gives them; Epic for any plan; Boss for Warlord.
    for (final perk in ['1日10チケット', '1日15チケット', '1日50チケット', 'エピックモード解放', 'ボスバトル解放']) {
      expect(find.text(perk), findsOneWidget, reason: perk);
    }
    // Promised before, but not what the game does.
    for (final gone in ['1日20チケット', '優先バトルキュー', '最大20戦略を保存', '最大50戦略を保存',
        '無制限の戦史', '全機能無制限', '全基本シナリオ解放']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
  });

  testWidgets("closing Play's sheet: the shop can be used again at once", (tester) async {
    final store = FakeStore()..onBuy = (_) => noPurchase(PurchaseStatus.canceled);
    await pumpGeneralsShop(tester, store, const Locale('ja'));

    await tester.tap(subscribeButtons.first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(store.bought.single.productId, ProductIds.sub500Monthly);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(subscribeButtons, findsNWidgets(2));
    expect(find.byType(SnackBar), findsNothing, reason: 'nothing to say');
  });

  for (final (locale, message) in const [
    (Locale('ja'), '次回の更新日から司令官プランに切り替わります。それまでは現在のプランをご利用いただけます'),
    (Locale('en'), 'The Commander plan starts on your next renewal date. Until then, you keep your current plan.'),
  ]) {
    testWidgets('switching to a lower plan says when it starts ($locale)', (tester) async {
      final store = FakeStore()
        ..past = [purchase(ProductIds.sub1000Monthly, 'old', open: false)]
        ..onBuy = (_) => purchase(ProductIds.sub1000Monthly, 'new');
      await pumpGeneralsShop(tester, store, locale);

      await tester.tap(subscribeButtons.first);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(subscribeButtons, findsNWidgets(2));
      expect(find.text(message), findsOneWidget);
    });
  }
}
