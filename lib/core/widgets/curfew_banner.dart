import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config/config_repository.dart';
import 'common.dart';

/// Shows the night-curfew notice (10 PM – 6 AM) while it is in force; re-checks every minute.
class CurfewBanner extends ConsumerStatefulWidget {
  const CurfewBanner({super.key, this.padding = EdgeInsets.zero});
  final EdgeInsets padding;

  @override
  ConsumerState<CurfewBanner> createState() => _CurfewBannerState();
}

class _CurfewBannerState extends ConsumerState<CurfewBanner> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final curfew = ref.watch(appConfigProvider).curfew;
    if (!curfew.activeAt()) return const SizedBox.shrink();
    return Padding(
      padding: widget.padding,
      child: InfoBanner(
        tone: StatusTone.warning,
        icon: Icons.nightlight_round,
        title: 'Night safety hours',
        message: '${curfew.text} Trips already in progress can be completed.',
      ),
    );
  }
}
