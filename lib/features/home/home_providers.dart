import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/auth_providers.dart';
import 'ad_tickets.dart';
import '../../services/ads/ad_service.dart';
import '../../services/ads/admob_ad_service.dart';
import '../../services/analytics/analytics_service.dart';
import '../../services/server_call.dart';
import '../../services/sound/sound_service_provider.dart';
import '../../core/constants/app_constants.dart';
import '../../core/utils/date_utils.dart';
import '../splash/splash_providers.dart';

// Analytics service provider
final analyticsServiceProvider = Provider<AnalyticsService>((ref) {
  return AnalyticsService();
});

// Ad service provider
final adServiceProvider = Provider<AdService>((ref) {
  return AdMobAdService(
    remoteConfigService: ref.watch(remoteConfigServiceProvider),
    soundService: ref.watch(soundServiceProvider),
  );
});

// Ticket count provider (from user model)
final ticketCountProvider = FutureProvider<int>((ref) async {
  final userModel = await ref.watch(currentUserModelProvider.future);
  return userModel?.ticketCount ?? 0;
});

/// The phone's clock. Tests replace it.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Today's date in Japan, which the daily tickets go by. It changes at midnight
/// there while the game is open, and when the player comes back to the game: a
/// timer stands still while the phone sleeps.
final japanDayProvider = Provider<DateTime>((ref) {
  final now = ref.watch(clockProvider)();
  final midnight = Timer(GameDateUtils.leftOfJapanDay(now), ref.invalidateSelf);
  final listener = AppLifecycleListener(onShow: ref.invalidateSelf);
  ref.onDispose(() {
    midnight.cancel();
    listener.dispose();
  });
  return GameDateUtils.japanDate(now);
});

/// Whether today's tickets are waiting: the label on the daily mission.
final dailyRewardAvailableProvider = Provider<bool>((ref) {
  final today = ref.watch(japanDayProvider);
  final user = ref.watch(currentUserModelProvider).valueOrNull;
  if (user == null) return false;
  // Null: never claimed.
  final last = user.lastDailyRewardAt;
  return last == null || GameDateUtils.japanDate(last) != today;
});

// Home controller state
class HomeControllerState {
  final bool isClaimingReward;
  final bool isWatchingAd;

  const HomeControllerState({
    this.isClaimingReward = false,
    this.isWatchingAd = false,
  });

  HomeControllerState copyWith({
    bool? isClaimingReward,
    bool? isWatchingAd,
  }) {
    return HomeControllerState(
      isClaimingReward: isClaimingReward ?? this.isClaimingReward,
      isWatchingAd: isWatchingAd ?? this.isWatchingAd,
    );
  }
}

/// Calls the server's claimDailyReward function, which adds today's tickets
/// and answers how many ("ticketsAdded"). Tests replace it.
final claimDailyCallProvider = Provider<Future<Map<String, dynamic>> Function()>((ref) {
  return () async {
    final data = await callServer('claimDailyReward');
    return Map<String, dynamic>.from(data as Map);
  };
});

class HomeController extends StateNotifier<HomeControllerState> {
  final Ref _ref;

  HomeController(this._ref) : super(const HomeControllerState());

  /// Claims today's tickets; returns how many the server added (it depends on
  /// the plan: 1, 10, 15 or 50; 0 if today's were claimed before), or null if
  /// that failed, for example without a connection.
  Future<int?> claimDailyReward() async {
    // Not from dailyRewardAvailableProvider: it says no as well while the
    // account is on its way. The server decides then.
    final last = _ref.read(currentUserModelProvider).valueOrNull?.lastDailyRewardAt;
    final now = _ref.read(clockProvider)();
    if (last != null && GameDateUtils.isTodayInJapan(last, now: now)) return 0;

    state = state.copyWith(isClaimingReward: true);
    try {
      var ticketsAdded = 0;
      try {
        // Must go through Cloud Function — Firestore rules block direct ticket writes
        final data = await _ref.read(claimDailyCallProvider)();
        ticketsAdded = (data['ticketsAdded'] as num?)?.toInt() ??
            AppConstants.dailyTicketsFree;

        final analytics = _ref.read(analyticsServiceProvider);
        await analytics.logTicketEarned(ticketsAdded, 'daily_reward');
      } on FirebaseFunctionsException catch (e) {
        // Claimed on another phone, say.
        if (e.code != 'already-exists') rethrow;
      }
      // The number of tickets changes together with the message.
      _ref.invalidate(currentUserModelProvider);
      await _ref.read(currentUserModelProvider.future);
      return ticketsAdded;
    } catch (e) {
      debugPrint('claimDailyReward failed: $e');
      return null;
    } finally {
      state = state.copyWith(isClaimingReward: false);
    }
  }

  /// Shows a rewarded ad for tickets. The server adds them when Google
  /// confirms the ad was watched to the end (see AdTickets); this waits for
  /// them to show in the user document.
  Future<AdTicketOutcome> watchAdForTickets() async {
    state = state.copyWith(isWatchingAd: true);
    try {
      final uid = FirebaseAuth.instance.currentUser?.uid;
      if (uid == null) return AdTicketOutcome.failed;
      final firestore = _ref.read(firestoreServiceProvider);
      final before = await firestore.getUserData(uid);
      if (before == null) return AdTicketOutcome.failed;
      // Don't play an ad that can't add tickets any more today.
      if (AdTickets.adsLeftToday(before) == 0) return AdTicketOutcome.dailyLimit;

      final adService = _ref.read(adServiceProvider);
      await adService.loadRewardedAd();
      final rewarded = await adService.showRewardedAd(
        serverUserId: uid,
        serverCustomData: AdTickets.purpose,
      );
      if (!rewarded) return AdTicketOutcome.notWatched;

      final analytics = _ref.read(analyticsServiceProvider);
      await analytics.logAdWatched('rewarded');
      final arrived = await AdTickets.waitForGrant(firestore.watchUser(uid), before);
      _ref.invalidate(currentUserModelProvider);
      if (!arrived) return AdTicketOutcome.pending;
      await analytics.logTicketEarned(AdTickets.perAd, 'ad_reward');
      return AdTicketOutcome.granted;
    } catch (e) {
      return AdTicketOutcome.failed;
    } finally {
      state = state.copyWith(isWatchingAd: false);
    }
  }
}

final homeControllerProvider =
    StateNotifierProvider<HomeController, HomeControllerState>((ref) {
  return HomeController(ref);
});
