// An ad or a ticket: before every third practice battle and while a tabletop
// battle is being judged, the player chooses to watch an ad or to skip it for
// one ticket. Both choices have to be readable; the second was very faint
// (2.1 to 1).
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations.dart';
import 'package:strategy_game/core/theme/app_colors.dart';
import 'package:strategy_game/core/theme/app_theme.dart';
import 'package:strategy_game/features/ai_notice/ai_notice_dialog.dart';
import 'package:strategy_game/features/auth/auth_providers.dart';
import 'package:strategy_game/features/battle/battle_providers.dart';
import 'package:strategy_game/features/battle/screens/battle_screen.dart';
import 'package:strategy_game/features/battle/widgets/general_staff_overlay.dart';
import 'package:strategy_game/features/game_mode_selection/game_mode_providers.dart';
import 'package:strategy_game/features/scenario_selection/scenario_providers.dart';
import 'package:strategy_game/features/splash/splash_providers.dart';
import 'package:strategy_game/models/game_config_model.dart';
import 'package:strategy_game/models/race_model.dart';
import 'package:strategy_game/services/game_config/game_config_providers.dart';
import 'package:strategy_game/services/local_storage/hive_storage_service.dart';
import 'package:strategy_game/services/sound/sound_service.dart';
import 'package:strategy_game/services/sound/sound_service_provider.dart';

import 'contrast.dart';

const _choices = {
  'ja': ['広告を見る（無料）', 'スキップ（チケット-1）'],
  'en': ['Watch Ad (Free)', 'Skip (-1 ticket)'],
};

/// A phone whose player has agreed to the AI notice.
class _Settings extends HiveStorageService {
  @override
  dynamic getSetting(String key, {dynamic defaultValue}) =>
      key == aiNoticeSettingKey ? aiNoticeVersion : defaultValue;
}

class _Silence implements SoundService {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

Widget _app(String lang, Widget screen) => MaterialApp(
  theme: AppTheme.darkTheme,
  locale: Locale(lang),
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: screen,
);

Future<void> _settle(WidgetTester tester) async {
  // Not pumpAndSettle: both screens have an animation without an end.
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void _expectReadable(WidgetTester tester, String lang, Color behind) {
  for (final choice in _choices[lang]!) {
    final style = tester
        .renderObject<RenderParagraph>(find.text(choice))
        .text
        .style!;
    expect(contrast(style.color!, behind), greaterThanOrEqualTo(4.5));
    expect(style.fontSize, greaterThanOrEqualTo(12));
  }
}

void main() {
  for (final lang in _choices.keys) {
    testWidgets('before a practice battle ($lang)', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            soundServiceProvider.overrideWithValue(_Silence()),
            hiveStorageServiceProvider.overrideWithValue(_Settings()),
            currentRaceProvider.overrideWithValue(
              RaceModel(
                id: 'r1',
                raceName: '鉄の軍団',
                worldviewKey: '1830_fantasy',
                stats: const {'strength': 5},
                createdAt: DateTime(2026, 12, 23),
              ),
            ),
            scenariosProvider.overrideWithValue(const []),
            gameConfigProvider.overrideWithValue(GameConfigModel.defaults()),
            effectiveTicketCostProvider.overrideWithValue(0),
            practicePlayCountProvider.overrideWith((ref) => 2),
          ],
          child: _app(
            lang,
            const BattleScreen(scenarioId: 's1', gameMode: 'practice'),
          ),
        ),
      );
      await _settle(tester);
      await tester.enterText(find.byType(TextField).first, 'Hold the ridge.');
      final submit = find.byType(ElevatedButton);
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await _settle(tester);

      final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
      _expectReadable(tester, lang, dialog.backgroundColor!);
    });

    for (final size in const [Size(390, 844), Size(320, 568)]) {
      testWidgets(
        'while a tabletop battle is judged ($lang, ${size.width.toInt()})',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final chosen = <int>[];
          await tester.pumpWidget(
            _app(
              lang,
              GeneralStaffOverlay(
                isVisible: true,
                onWatchAd: () => chosen.add(0),
                onSkip: () => chosen.add(1),
              ),
            ),
          );
          await _settle(tester);

          _expectReadable(tester, lang, AppColors.darkBackground);
          for (final choice in _choices[lang]!) {
            await tester.tap(find.text(choice));
          }
          expect(chosen, [0, 1]);

          // Its texts change every two seconds: let the last wait run out.
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(seconds: 2));
        },
      );
    }
  }
}
