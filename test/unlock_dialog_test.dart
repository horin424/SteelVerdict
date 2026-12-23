// The window that opens a locked scenario names it as the list does: it showed
// the English name in the Japanese app.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/scenario_selection/widgets/unlock_dialog.dart';
import 'package:strategy_game/features/shop/shop_providers.dart';
import 'package:strategy_game/models/scenario_model.dart';
import 'package:strategy_game/models/user_model.dart';

void main() {
  final locked = ScenarioModel.defaults().firstWhere(
    (s) => s.scenarioId == 'scenario_003',
  );
  for (final (lang, name, other) in const [
    ('ja', 'ドラゴン谷の強襲', 'Dragon Valley Assault'),
    ('en', 'Dragon Valley Assault', 'ドラゴン谷の強襲'),
  ]) {
    testWidgets("the scenario's name in the app's language ($lang)", (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            productsProvider.overrideWith((ref) async => const []),
            currentUserModelProvider.overrideWith(
              (ref) async => UserModel.empty('u'),
            ),
          ],
          child: MaterialApp(
            locale: Locale(lang),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: UnlockDialog(scenario: locked, onUnlocked: () {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      expect(find.text(other), findsNothing);
    });
  }
}
