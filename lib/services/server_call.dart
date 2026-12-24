import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';

/// How much longer than Google's own limit a call may take: that one starts
/// only with the request, after a new sign-in token has been fetched, say.
const _more = Duration(seconds: 10);

/// Calls the server's function [name] with [data] and gives its answer.
///
/// Every call goes through here, because Google's library for Android may
/// never come back: if the connection fails while the answer is arriving, it
/// says nothing, not even when its own time [limit] is over, and the player
/// saw the wheel for ever. So the app ends the wait itself, with a
/// [TimeoutException]. The server may have done its work all the same: only
/// its answer is lost.
///
/// Google repaired this in firebase-functions 23.0.1, which comes with
/// firebase_core 5.3.0 (Flutter 3.44 or later).
Future<dynamic> callServer(
  String name, {
  Object? data,
  Duration limit = const Duration(minutes: 1),
}) async {
  final callable = FirebaseFunctions.instance.httpsCallable(
    name,
    options: HttpsCallableOptions(timeout: limit),
  );
  final result = await callable.call<dynamic>(data).timeout(limit + _more);
  return result.data;
}
