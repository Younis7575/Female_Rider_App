import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/routes.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/presentation/session_controller.dart';
import '../data/staff_models.dart';
import '../data/staff_repository.dart';

final staffInboxProvider = FutureProvider.autoDispose.family<StaffInbox, String>((ref, box) {
  return ref.watch(staffRepositoryProvider).inbox(box);
});

/// CSR home: every rider/driver request in one inbox (Open · Mine · Closed).
class StaffInboxScreen extends ConsumerStatefulWidget {
  const StaffInboxScreen({super.key});

  @override
  ConsumerState<StaffInboxScreen> createState() => _StaffInboxScreenState();
}

class _StaffInboxScreenState extends ConsumerState<StaffInboxScreen> with SingleTickerProviderStateMixin {
  static const _boxes = ['open', 'mine', 'closed'];
  late final TabController _tabs = TabController(length: 3, vsync: this);
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      for (final b in _boxes) {
        ref.invalidate(staffInboxProvider(b));
      }
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _logout() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Log out')),
        ],
      ),
    );
    if (ok == true) await ref.read(sessionProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider);
    final staff = session is SessionStaff ? session.staff : null;
    final counts = ref.watch(staffInboxProvider('open')).value;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.night,
        foregroundColor: Colors.white,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Support inbox', style: AppText.h3.copyWith(color: Colors.white)),
          if (staff != null) Text(staff.name, style: AppText.caption.copyWith(color: Colors.white70)),
        ]),
        actions: [IconButton(tooltip: 'Log out', onPressed: _logout, icon: const Icon(Icons.logout_rounded))],
        bottom: TabBar(
          controller: _tabs,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          indicatorColor: AppColors.roseAccent,
          tabs: [
            Tab(text: counts == null ? 'Open' : 'Open (${counts.open})'),
            Tab(text: counts == null ? 'Mine' : 'Mine (${counts.mine})'),
            const Tab(text: 'Closed'),
          ],
        ),
      ),
      body: TabBarView(controller: _tabs, children: [for (final b in _boxes) _TicketList(box: b)]),
    );
  }
}

class _TicketList extends ConsumerWidget {
  const _TicketList({required this.box});
  final String box;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(staffInboxProvider(box));
    return RefreshIndicator(
      color: AppColors.crimson,
      onRefresh: () => ref.refresh(staffInboxProvider(box).future),
      child: AsyncView<StaffInbox>(
        value: data,
        onRetry: () => ref.invalidate(staffInboxProvider(box)),
        data: (inbox) {
          if (inbox.items.isEmpty) {
            return ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
              const SizedBox(height: 80),
              EmptyState(
                icon: box == 'closed' ? Icons.inventory_2_outlined : Icons.mark_chat_read_outlined,
                title: box == 'closed' ? 'No closed tickets' : 'All caught up',
                message: box == 'closed' ? 'Closed tickets appear here.' : 'New requests from riders and drivers will appear here.',
              ),
            ]);
          }
          return ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(AppSpace.md),
            itemCount: inbox.items.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpace.sm),
            itemBuilder: (_, i) => _TicketTile(t: inbox.items[i], onReturn: () => ref.invalidate(staffInboxProvider(box))),
          );
        },
      ),
    );
  }
}

class _TicketTile extends StatelessWidget {
  const _TicketTile({required this.t, required this.onReturn});
  final StaffTicketSummary t;
  final VoidCallback onReturn;

  @override
  Widget build(BuildContext context) {
    final urgent = t.priority == 'high' || t.priority == 'urgent';
    return AppCard(
      onTap: () async {
        await context.push(Routes.staffTicket(t.id));
        onReturn();
      },
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        AppAvatar(name: t.fromName, size: 44),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(t.fromName ?? 'User', style: AppText.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
              Text(formatRelative(t.updatedAt), style: AppText.caption),
            ]),
            const SizedBox(height: 2),
            Text(t.subject, style: AppText.label, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (t.lastMessage != null) ...[
              const SizedBox(height: 2),
              Text('${t.lastFrom == 'support' ? 'You: ' : ''}${t.lastMessage}', style: AppText.bodySm, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
            const SizedBox(height: AppSpace.xs),
            Wrap(spacing: 6, runSpacing: 6, children: [
              StatusChip(label: t.fromRole == 'driver' ? 'Driver' : 'Rider', tone: StatusTone.info, dense: true),
              StatusChip(label: t.category.replaceAll('_', ' '), dense: true),
              if (urgent) const StatusChip(label: 'High priority', tone: StatusTone.danger, dense: true),
              if (t.waitingForSupport) const StatusChip(label: 'Needs reply', tone: StatusTone.warning, dense: true),
              if (t.isClosed) const StatusChip(label: 'Closed', tone: StatusTone.success, dense: true),
              if (t.assignee != null && !t.isClosed) StatusChip(label: t.assignee!, icon: Icons.person_outline_rounded, dense: true),
            ]),
          ]),
        ),
      ]),
    );
  }
}
