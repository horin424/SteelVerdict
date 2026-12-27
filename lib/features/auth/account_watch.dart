import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/user_model.dart';
import 'auth_providers.dart';

/// Watched by App: listens to the player's account on the server and shows
/// what is new in it.
///
/// Otherwise the app reads the account only at sign-in and after what the
/// player does. A plan that ended by itself went unnoticed until the next
/// battle or start: the shop still called it the current plan and didn't sell
/// it again.
///
/// Reading once when the game comes back to the front is not enough: Android
/// lets a game that was away onto the network again only a moment later, and a
/// read in that moment gives the old account (seen on Android 16).
final accountWatchProvider = Provider<void>((ref) {
  final uid = ref.watch(localDataUidProvider);
  if (uid == null) return;
  final account = ref.watch(firestoreServiceProvider).watchUser(uid);
  final subscription = account.listen(
    (now) {
      final shown = ref.read(currentUserModelProvider).valueOrNull;
      // The account was just deleted, or is still being read the first time.
      if (now == null || shown == null) return;
      if (_content(now) == _content(shown)) return;
      ref.invalidate(currentUserModelProvider);
    },
    // At sign-out, for example. What is shown stays.
    onError: (Object e) => debugPrint('accountWatchProvider: $e'),
  );
  ref.onDispose(subscription.cancel);
});

/// What the account says, without its two dates: no page shows them, and an
/// account that lacks them gets the present time.
String _content(UserModel user) => jsonEncode(
  user.toJson()
    ..remove('lastLoginAt')
    ..remove('createdAt'),
);
