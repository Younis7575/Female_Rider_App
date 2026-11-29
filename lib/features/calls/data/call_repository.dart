import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/json.dart';

/// Credentials to join a trip's private Agora voice channel.
class CallJoin {
  const CallJoin({required this.appId, required this.channel, required this.uid, required this.token, required this.callId});
  final String appId;
  final String channel;
  final int uid;
  final String token;
  final String callId;

  factory CallJoin.fromJson(Json j) => CallJoin(
    appId: asString(j['app_id']),
    channel: asString(j['channel']),
    uid: asInt(j['uid']),
    token: asString(j['token']),
    callId: asString(asMap(j['call'])['id']),
  );
}

class CallRepository {
  CallRepository(this._api);
  final ApiClient _api;

  Future<CallJoin> start(String tripId) async => CallJoin.fromJson((await _api.post('/trips/$tripId/call')).dataMap);
  Future<CallJoin> answer(String tripId) async => CallJoin.fromJson((await _api.post('/trips/$tripId/call/answer')).dataMap);
  Future<void> end(String tripId) async => _api.post('/trips/$tripId/call/end');
}

final callRepositoryProvider = Provider<CallRepository>((ref) => CallRepository(ref.watch(apiClientProvider)));
