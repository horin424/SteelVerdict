import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/constants/app_constants.dart';
import '../../models/game_config_model.dart';
import '../../features/auth/auth_providers.dart';

/// Opens a listener on the game config document in Firestore. A missing or
/// unreadable document gives the defaults. Tests replace this with their own
/// stream.
final gameConfigSourceProvider = Provider<Stream<GameConfigModel> Function()>((ref) {
  return () => FirebaseFirestore.instance
          .collection(AppConstants.firestoreSystemConfig)
          .doc(AppConstants.firestoreGameConfig)
          .snapshots()
          .map((snapshot) {
        if (!snapshot.exists || snapshot.data() == null) {
          return GameConfigModel.defaults();
        }
        try {
          return GameConfigModel.fromJson(snapshot.data()!);
        } catch (e) {
          return GameConfigModel.defaults();
        }
      });
});

/// The game config as it arrives from Firestore, for the signed-in account.
///
/// The rules let only signed-in players read system_config, so a listener
/// opened while signed in fails when the player signs out, and a failed
/// Firestore listener never recovers. This provider used to open one listener
/// for the life of the app, so after a sign-out and a sign-in (or deleting the
/// account and starting again) the config never came back and the world list
/// showed only the built-in default world until the app was restarted.
///
/// It now follows the sign-in: no listener while signed out, and a new one for
/// each account that signs in. While a new listener starts, the provider keeps
/// the last config it had (see gameConfigProvider).
final gameConfigStreamProvider = StreamProvider<GameConfigModel>((ref) {
  final uid = ref.watch(localDataUidProvider);
  if (uid == null) return const Stream<GameConfigModel>.empty();
  return ref.watch(gameConfigSourceProvider)();
});

/// Whether the config has actually arrived from Firestore.
///
/// gameConfigProvider hands out GameConfigModel.defaults() while the stream is
/// still loading, and that fallback contains exactly one worldview. Anything
/// drawing a list of worlds therefore shows a single world for the first moment
/// after launch and the full set once the snapshot lands - reported as "on a new
/// account only one world setting appears, and after playing a match all six
/// appear". Playing a match was incidental; the stream had simply arrived by
/// then.
///
/// Screens that list worlds should wait for this rather than render the
/// fallback as though it were the real configuration.
final gameConfigLoadedProvider = Provider<bool>((ref) {
  return ref.watch(gameConfigStreamProvider).hasValue;
});

/// Synchronous provider that returns the latest game config.
///
/// The last config that arrived, also while a new listener starts after a
/// sign-in and after a listener error: the config is the same for every
/// account, and falling back to the defaults there would show one world.
/// The defaults only before the first config arrives.
final gameConfigProvider = Provider<GameConfigModel>((ref) {
  return ref.watch(gameConfigStreamProvider).valueOrNull ??
      GameConfigModel.defaults();
});

/// Whether the current user is an admin (in dev_uids list).
final isAdminProvider = Provider<bool>((ref) {
  final authState = ref.watch(authStateChangesProvider);
  final uid = authState.valueOrNull?.uid;
  if (uid == null) return false;
  final config = ref.watch(gameConfigProvider);
  return config.devUids.contains(uid);
});
