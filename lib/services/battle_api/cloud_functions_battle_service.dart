import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import '../server_call.dart';
import 'battle_api_service.dart';

class CloudFunctionsBattleService implements BattleApiService {
  @override
  Future<BattleResponse> submitBattle(BattleRequest request) async {
    try {
      final data = await callServer(
        'submitBattle',
        data: request.toJson(),
        limit: const Duration(seconds: 90),
      );

      return BattleResponse.fromJson(data as Map<String, dynamic>);
    } on FirebaseFunctionsException catch (e) {
      // Never fabricate a result. A failed call must surface as a failure so the
      // player retries, rather than being shown an invented victory or defeat
      // that also gets written into their war history.
      debugPrint('Cloud Functions error: ${e.code} - ${e.message}');
      rethrow;
    }
  }
}
