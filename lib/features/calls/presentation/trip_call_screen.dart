import 'dart:async';

import 'package:agora_rtc_engine/agora_rtc_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/widgets.dart';
import '../../trips/data/trip_repository.dart';
import '../../trips/domain/trip_models.dart';
import '../data/call_repository.dart';
import 'incoming_call_watcher.dart';

enum _Phase { incoming, connecting, ringing, connected, ended }

/// Private in-app voice call between a trip's rider and driver (no phone numbers shared).
class TripCallScreen extends ConsumerStatefulWidget {
  const TripCallScreen({super.key, required this.tripId, this.incoming = false});
  final String tripId;
  final bool incoming;

  @override
  ConsumerState<TripCallScreen> createState() => _TripCallScreenState();
}

class _TripCallScreenState extends ConsumerState<TripCallScreen> {
  static const _ringTimeout = Duration(seconds: 45);

  RtcEngine? _engine;
  Trip? _trip;
  _Phase _phase = _Phase.connecting;
  String? _endReason;
  bool _muted = false;
  bool _speaker = false;
  bool _remoteJoined = false;
  int _seconds = 0;
  Timer? _ticker;
  Timer? _poll;
  Timer? _ringTimer;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    ref.read(callInProgressProvider.notifier).set(widget.tripId);
    _phase = widget.incoming ? _Phase.incoming : _Phase.connecting;
    _loadTrip();
    _poll = Timer.periodic(const Duration(seconds: 2), (_) => _loadTrip());
    if (!widget.incoming) _start();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _poll?.cancel();
    _ringTimer?.cancel();
    _releaseEngine();
    Future.microtask(() => ref.read(callInProgressProvider.notifier).set(null));
    super.dispose();
  }

  TripPerson? get _other {
    final t = _trip;
    if (t == null) return null;
    return t.viewerRole == 'driver' ? t.customer : t.driver;
  }

  Future<void> _loadTrip() async {
    try {
      final t = await ref.read(tripRepositoryProvider).trip(widget.tripId);
      if (!mounted) return;
      setState(() => _trip = t);
      // The other side declined / hung up / the call timed out.
      if (t.call == null && (_phase == _Phase.incoming || _phase == _Phase.ringing || (_phase == _Phase.connected && !_remoteJoined))) {
        _finish(_phase == _Phase.incoming ? 'Call ended' : (_phase == _Phase.ringing ? 'No answer' : 'Call ended'), notifyServer: false);
      } else if (!t.isActive) {
        _finish('Trip ended', notifyServer: false);
      }
    } catch (_) {}
  }

  Future<bool> _micPermission() async {
    final status = await Permission.microphone.request();
    if (status.isGranted) return true;
    if (mounted) {
      showSnack(context, 'Allow microphone access to make calls.', error: true);
      if (status.isPermanentlyDenied) await openAppSettings();
    }
    return false;
  }

  Future<void> _start() async {
    if (!await _micPermission()) return _finish('Microphone not allowed', notifyServer: false);
    try {
      final join = await ref.read(callRepositoryProvider).start(widget.tripId);
      if (!mounted) return;
      setState(() => _phase = _Phase.ringing);
      _ringTimer = Timer(_ringTimeout, () {
        if (_phase == _Phase.ringing) _finish('No answer');
      });
      await _join(join);
    } on ApiException catch (e) {
      _finish(e.message, notifyServer: false);
    } catch (e) {
      _finish(errorMessage(e), notifyServer: false);
    }
  }

  Future<void> _accept() async {
    if (!await _micPermission()) return;
    setState(() => _phase = _Phase.connecting);
    try {
      final join = await ref.read(callRepositoryProvider).answer(widget.tripId);
      await _join(join);
      if (mounted) _onConnected();
    } on ApiException catch (e) {
      _finish(e.message, notifyServer: false);
    } catch (e) {
      _finish(errorMessage(e), notifyServer: false);
    }
  }

  Future<void> _join(CallJoin j) async {
    final engine = createAgoraRtcEngine();
    _engine = engine;
    await engine.initialize(RtcEngineContext(appId: j.appId, channelProfile: ChannelProfileType.channelProfileCommunication));
    engine.registerEventHandler(RtcEngineEventHandler(
      onUserJoined: (_, _, _) {
        _remoteJoined = true;
        if (mounted) _onConnected();
      },
      onUserOffline: (_, _, _) => _finish('Call ended'),
      onError: (err, msg) {
        if (err == ErrorCodeType.errInvalidToken || err == ErrorCodeType.errTokenExpired) _finish('Call failed');
      },
    ));
    await engine.enableAudio();
    await engine.setDefaultAudioRouteToSpeakerphone(false);
    await engine.joinChannel(
      token: j.token,
      channelId: j.channel,
      uid: j.uid,
      options: const ChannelMediaOptions(
        clientRoleType: ClientRoleType.clientRoleBroadcaster,
        channelProfile: ChannelProfileType.channelProfileCommunication,
        publishMicrophoneTrack: true,
        autoSubscribeAudio: true,
      ),
    );
  }

  void _onConnected() {
    if (_phase == _Phase.connected || _phase == _Phase.ended) return;
    _ringTimer?.cancel();
    setState(() => _phase = _Phase.connected);
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _seconds++);
    });
  }

  Future<void> _releaseEngine() async {
    final e = _engine;
    _engine = null;
    if (e == null) return;
    try {
      await e.leaveChannel();
      await e.release();
    } catch (_) {}
  }

  Future<void> _finish(String reason, {bool notifyServer = true}) async {
    if (_closing) return;
    _closing = true;
    _ticker?.cancel();
    _poll?.cancel();
    _ringTimer?.cancel();
    if (mounted) {
      setState(() {
        _phase = _Phase.ended;
        _endReason = reason;
      });
    }
    await _releaseEngine();
    if (notifyServer) {
      try {
        await ref.read(callRepositoryProvider).end(widget.tripId);
      } catch (_) {}
    }
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    if (mounted && context.canPop()) context.pop();
  }

  void _toggleMute() {
    setState(() => _muted = !_muted);
    _engine?.muteLocalAudioStream(_muted);
  }

  void _toggleSpeaker() {
    setState(() => _speaker = !_speaker);
    _engine?.setEnableSpeakerphone(_speaker);
  }

  String get _status => switch (_phase) {
    _Phase.incoming => 'Incoming call…',
    _Phase.connecting => 'Connecting…',
    _Phase.ringing => 'Ringing…',
    _Phase.connected => '${(_seconds ~/ 60).toString().padLeft(2, '0')}:${(_seconds % 60).toString().padLeft(2, '0')}',
    _Phase.ended => _endReason ?? 'Call ended',
  };

  @override
  Widget build(BuildContext context) {
    final other = _other;
    final role = _trip?.viewerRole == 'driver' ? 'Your rider' : 'Your driver';
    return PopScope(
      canPop: _phase == _Phase.ended,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish(_phase == _Phase.incoming ? 'Declined' : 'Call ended');
      },
      child: Scaffold(
        backgroundColor: AppColors.night,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Column(children: [
              const SizedBox(height: AppSpace.xl),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                const Icon(Icons.lock_rounded, size: 14, color: Colors.white54),
                const SizedBox(width: 6),
                Text('Private FemaleRider call · number hidden', style: AppText.caption.copyWith(color: Colors.white54)),
              ]),
              const Spacer(),
              AppAvatar(url: other?.photoUrl, name: other?.firstName, size: 112, dark: true),
              const SizedBox(height: AppSpace.lg),
              Text(other?.firstName ?? '…', style: AppText.h1.copyWith(color: Colors.white)),
              const SizedBox(height: 4),
              Text(role, style: AppText.body.copyWith(color: Colors.white60)),
              const SizedBox(height: AppSpace.md),
              Text(_status, key: const ValueKey('call-status'), style: AppText.h3.copyWith(color: AppColors.roseAccent)),
              const Spacer(flex: 2),
              if (_phase == _Phase.incoming)
                Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  _RoundButton(icon: Icons.call_end_rounded, color: AppColors.danger, label: 'Decline', onTap: () => _finish('Declined')),
                  _RoundButton(icon: Icons.call_rounded, color: AppColors.success, label: 'Accept', onTap: _accept),
                ])
              else if (_phase != _Phase.ended)
                Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  _RoundButton(
                    icon: _muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    color: _muted ? Colors.white : AppColors.nightSoft,
                    iconColor: _muted ? AppColors.night : Colors.white,
                    label: _muted ? 'Unmute' : 'Mute',
                    onTap: _toggleMute,
                  ),
                  _RoundButton(icon: Icons.call_end_rounded, color: AppColors.danger, label: 'End', onTap: () => _finish('Call ended')),
                  _RoundButton(
                    icon: _speaker ? Icons.volume_up_rounded : Icons.hearing_rounded,
                    color: _speaker ? Colors.white : AppColors.nightSoft,
                    iconColor: _speaker ? AppColors.night : Colors.white,
                    label: 'Speaker',
                    onTap: _toggleSpeaker,
                  ),
                ]),
              const SizedBox(height: AppSpace.xl),
            ]),
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.icon, required this.color, required this.label, required this.onTap, this.iconColor = Colors.white});
  final IconData icon;
  final Color color;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
    Material(
      color: color,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(width: 68, height: 68, child: Icon(icon, color: iconColor, size: 30)),
      ),
    ),
    const SizedBox(height: 8),
    Text(label, style: AppText.caption.copyWith(color: Colors.white70)),
  ]);
}
