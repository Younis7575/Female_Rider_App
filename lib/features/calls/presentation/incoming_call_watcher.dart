import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/routes.dart';
import '../../../core/router/app_router.dart';
import '../../auth/presentation/session_controller.dart';
import '../../trips/data/trip_repository.dart';

/// Trip id of the call screen currently open (null = none).
class CallInProgress extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? tripId) => state = tripId;
}

final callInProgressProvider = NotifierProvider<CallInProgress, String?>(CallInProgress.new);

/// While the user has an active trip, checks every few seconds whether the other person
/// is calling and opens the incoming-call screen. Works without sockets or push.
class IncomingCallWatcher {
  IncomingCallWatcher(this._ref, this._router);
  final Ref _ref;
  final GoRouter _router;
  Timer? _timer;
  String? _lastShownCallId;
  bool _busy = false;

  void start() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _check());
  }

  void dispose() => _timer?.cancel();

  Future<void> _check() async {
    if (_busy) return;
    final session = _ref.read(sessionProvider);
    final tripId = session is SessionSignedIn ? session.me.activeTripId : null;
    if (tripId == null || _ref.read(callInProgressProvider) != null) return;
    _busy = true;
    try {
      final trip = await _ref.read(tripRepositoryProvider).trip(tripId);
      final call = trip.call;
      if (trip.hasIncomingCall && call != null && call.id != _lastShownCallId && _ref.read(callInProgressProvider) == null) {
        _lastShownCallId = call.id;
        unawaited(_router.push(Routes.tripCall(tripId, incoming: true)));
      }
    } catch (_) {
    } finally {
      _busy = false;
    }
  }
}

final incomingCallWatcherProvider = Provider<IncomingCallWatcher>((ref) {
  final w = IncomingCallWatcher(ref, ref.watch(routerProvider));
  ref.onDispose(w.dispose);
  return w..start();
});
