// Build 7, four small fixes for the release in English-speaking countries:
// - the stat chips in Aces High read MAX twice in English (client OK 9 Dec 2026);
// - the English chronicle was justified, with wide gaps between the words
//   (client OK 9 Dec 2026);
// - Settings showed the plan with a yen price in every country (kojoz 9 Dec);
// - "Survived 1 days" (kojoz 9 Dec).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:strategy_game/core/l10n/app_localizations_en.dart';
import 'package:strategy_game/core/l10n/app_localizations_ja.dart';
import 'package:strategy_game/features/battle/widgets/battle_stats_summary.dart';
import 'package:strategy_game/features/settings/tier_display_name.dart';
import 'package:strategy_game/features/war_history/widgets/parchment_render_widget.dart';
import 'package:strategy_game/models/user_model.dart';

void main() {
  group('stat chips', () {
    // Aces High's stat keys in the live config, in their order.
    const acesHigh = ['durability', 'maneuverability', 'maxSpeed', 'firepower', 'maxAltitude', 'acceleration'];

    test('Aces High in English: six different badges, no MAX', () {
      final badges = acesHigh.map((k) => statAbbrev(k, 'en')).toList();
      expect(badges, ['DUR', 'MAN', 'MS', 'FIR', 'MA', 'ACC']);
      expect(badges.toSet().length, 6);
    });

    test('snake_case keys get initials too', () {
      expect(statAbbrev('max_speed', 'en'), 'MS');
      expect(statAbbrev('max_altitude', 'en'), 'MA');
    });

    test('one-word keys keep their first three letters', () {
      expect(statAbbrev('strength', 'en'), 'STR');
      expect(statAbbrev('wisdom', 'en'), 'WIS');
      expect(statAbbrev('life', 'en'), 'LIF');
    });

    test('Japanese badges are unchanged', () {
      expect(statAbbrev('maxSpeed', 'ja'), '速');
      expect(statAbbrev('maxAltitude', 'ja'), '高');
      expect(statAbbrev('strength', 'ja'), '力');
      expect(statAbbrev('artistry', 'ja'), '芸');
    });

    test('a key the Japanese map lacks falls back to the English badge', () {
      expect(statAbbrev('fuelCapacity', 'ja'), 'FC');
    });
  });

  group('chronicle alignment', () {
    test('Japanese is justified, as before', () {
      expect(
        chronicleTextAlign('世界の崩壊は静寂と共に訪れた。電気が途絶え、電話の回線が沈黙したその夜、郊外の住宅街は乗っ取られていた。'),
        TextAlign.justify,
      );
    });

    test('English is flush left', () {
      expect(
        chronicleTextAlign('The neighborhood has fallen silent, save for the distant, hollow wails echoing against the asphalt.'),
        TextAlign.start,
      );
    });

    test('a Japanese race name in an English chronicle keeps it flush left', () {
      expect(chronicleTextAlign('The くろがねの騎士団 held the ridge until dawn, then fell back to the river.'), TextAlign.start);
    });

    test('an aircraft name in a Japanese chronicle keeps it justified', () {
      expect(chronicleTextAlign('暁の翼はF-15の編隊を高度優位から迎え撃った。'), TextAlign.justify);
    });

    test('empty text', () {
      expect(chronicleTextAlign(''), TextAlign.start);
    });
  });

  group('days survived', () {
    test('English: one day, other days', () {
      final en = AppLocalizationsEn();
      expect(en.battleSurvivedDays(1), 'Survived 1 day');
      expect(en.battleSurvivedDays(9), 'Survived 9 days');
      expect(en.battleSurvivedDays(0), 'Survived 0 days');
    });

    test('Japanese is unchanged', () {
      final ja = AppLocalizationsJa();
      expect(ja.battleSurvivedDays(1), '1日間生存');
      expect(ja.battleSurvivedDays(7), '7日間生存');
    });
  });

  group('plan name in Settings', () {
    test('no yen price in either language', () {
      for (final l10n in [AppLocalizationsEn(), AppLocalizationsJa()]) {
        for (final tier in SubscriptionTier.values) {
          expect(tierDisplayName(tier, l10n), isNot(contains('¥')), reason: '${l10n.localeName} $tier');
        }
      }
    });

    test('the plan names, as in the shop', () {
      final en = AppLocalizationsEn();
      expect(tierDisplayName(SubscriptionTier.free, en), en.subscriptionFree);
      expect(tierDisplayName(SubscriptionTier.sub500, en), 'Commander');
      expect(tierDisplayName(SubscriptionTier.sub1000, en), 'General');
      expect(tierDisplayName(SubscriptionTier.sub3000, en), 'Warlord');
      final ja = AppLocalizationsJa();
      expect(tierDisplayName(SubscriptionTier.sub500, ja), '司令官');
      expect(tierDisplayName(SubscriptionTier.sub1000, ja), '将軍');
      expect(tierDisplayName(SubscriptionTier.sub3000, ja), '覇王');
    });
  });
}
