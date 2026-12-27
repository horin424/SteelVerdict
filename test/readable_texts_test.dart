// Labels a player has to read, on the real screens: each needs a contrast of
// at least 4.5 to what is behind it (WCAG 2, level AA, small texts). Many had
// 1.2 to 2.5: dark brown on navy, dark red on navy, green on blue.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/constants/app_constants.dart';
import 'package:strategy_game/core/constants/route_names.dart';
import 'package:strategy_game/core/theme/app_colors.dart';
import 'package:strategy_game/core/theme/app_text_styles.dart';
import 'contrast.dart';
import 'whole_app.dart';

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
      [
        'ショップ',
        'アカウント',
        '種族',
        '設定',
        'サポート',
        'Steel Verdict v${AppConstants.appVersion}',
      ],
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
      'battle types',
      [RouteNames.home, RouteNames.battleType],
      ['伝説的な敵との極限の戦い。', '覇王サブスクリプションが必要', '5'],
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
      // Long enough to show a whole page.
      await openApp(
        tester,
        path,
        size: const Size(390, 2600),
        signedIn: signedIn,
        hasRace: hasRace,
        config: name == 'battle types' ? gameWithEveryType() : null,
      );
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
      await closeApp(tester);
    });
  }
}
