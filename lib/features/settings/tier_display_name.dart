import '../../core/l10n/app_localizations.dart';
import '../../models/user_model.dart';

/// The plan's name as Settings shows it: "Commander", 司令官, and so on.
///
/// No price after the name. Until build 7 it read "Commander (¥500)" in every
/// country, a yen amount that was wrong everywhere but Japan; the shop shows
/// Google Play's own price for each country.
String tierDisplayName(SubscriptionTier tier, AppLocalizations l10n) {
  switch (tier) {
    case SubscriptionTier.free:
      return l10n.subscriptionFree;
    case SubscriptionTier.sub500:
      return l10n.subscriptionCommander;
    case SubscriptionTier.sub1000:
      return l10n.subscriptionGeneral;
    case SubscriptionTier.sub3000:
      return l10n.subscriptionWarlord;
  }
}
