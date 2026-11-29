import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import 'staff_models.dart';

class StaffRepository {
  StaffRepository(this._api);
  final ApiClient _api;

  Future<StaffUser> me() async => StaffUser.fromJson((await _api.get('/staff/me')).dataMap);
  Future<void> logout() async => _api.post('/staff/logout');
  Future<void> registerDevice(String token, String platform) async =>
      _api.post('/staff/devices', data: {'token': token, 'platform': platform});
  Future<void> removeDevice(String token) async => _api.delete('/staff/devices', data: {'token': token});

  Future<StaffInbox> inbox(String box) async => StaffInbox.fromJson((await _api.get('/staff/tickets', query: {'box': box})).dataMap);
  Future<StaffTicket> ticket(String ref) async => StaffTicket.fromJson((await _api.get('/staff/tickets/$ref')).dataMap);
  Future<StaffTicket> reply(String ref, String message, {bool internal = false}) async =>
      StaffTicket.fromJson((await _api.post('/staff/tickets/$ref/messages', data: {'message': message, 'internal': internal})).dataMap);
  Future<StaffTicket> claim(String ref) async => StaffTicket.fromJson((await _api.post('/staff/tickets/$ref/claim')).dataMap);
  Future<StaffTicket> close(String ref, {String? message}) async =>
      StaffTicket.fromJson((await _api.post('/staff/tickets/$ref/close', data: {'message': ?message})).dataMap);
  Future<StaffTicket> reopen(String ref) async => StaffTicket.fromJson((await _api.post('/staff/tickets/$ref/reopen')).dataMap);
}

final staffRepositoryProvider = Provider<StaffRepository>((ref) => StaffRepository(ref.watch(apiClientProvider)));
