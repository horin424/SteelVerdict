import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_colors.dart';
import 'package:strategy_game/features/admin/screens/admin_scenario_editor.dart';
import 'package:strategy_game/features/admin/screens/admin_worldview_editor.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';

/// The chosen row of an admin list is highlighted. Flutter paints that on the
/// Material behind the row, so a coloured box in between hides it; Flutter
/// 3.47 also reports it as an error.
void main() {
  final config = GameConfigModel.fromJson({
    'worldviews': {
      'alpha_world': {'title': 'Alpha', 'common_judgment': 'a', 'worldview_description': 'a'},
    },
    'scenarios': {
      'first': {'title': 'First', 'worldviewKey': 'alpha_world', 'difficulty': 1, 'isFree': true, 'isUnlocked': true},
    },
  });

  for (final (name, screen, row) in [
    ('world list', const AdminWorldviewEditor(), 'ID: alpha_world'),
    ('scenario list', const AdminScenarioEditor(), 'First'),
  ]) {
    testWidgets('$name: nothing hides the highlight of the chosen row', (tester) async {
      tester.view.physicalSize = const Size(1080, 2340); // 360 x 780 dp at 3x
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [gameConfigProvider.overrideWithValue(config)],
        child: MaterialApp(
          locale: const Locale('ja'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: screen,
        ),
      ));
      await tester.pumpAndSettle();

      final tile = find.widgetWithText(ListTile, row);
      final behind = find.ancestor(of: tile, matching: find.byType(Material)).first;
      expect(tester.widget<Material>(behind).color, AppColors.navyMid);
    });
  }
}
