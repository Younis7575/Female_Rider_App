import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../data/staff_models.dart';
import '../data/staff_repository.dart';

/// Chat with the rider/driver who opened the ticket; reply, take it, close or reopen.
class StaffTicketScreen extends ConsumerStatefulWidget {
  const StaffTicketScreen({super.key, required this.reference});
  final String reference;

  @override
  ConsumerState<StaffTicketScreen> createState() => _StaffTicketScreenState();
}

class _StaffTicketScreenState extends ConsumerState<StaffTicketScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  StaffTicket? _ticket;
  Object? _error;
  bool _sending = false;
  bool _internal = false;
  Timer? _poll;

  StaffRepository get _repo => ref.read(staffRepositoryProvider);

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final t = await _repo.ticket(widget.reference);
      if (!mounted) return;
      final grew = (t.messages.length) != (_ticket?.messages.length ?? -1);
      setState(() {
        _ticket = t;
        _error = null;
      });
      if (grew) _toBottom();
    } catch (e) {
      if (mounted && !silent) setState(() => _error = e);
    }
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.animateTo(_scroll.position.maxScrollExtent, duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      });

  Future<void> _act(Future<StaffTicket> Function() fn, {String? done}) async {
    try {
      final t = await fn();
      if (!mounted) return;
      setState(() => _ticket = t);
      _toBottom();
      if (done != null) showSnack(context, done, success: true);
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    await _act(() => _repo.reply(widget.reference, text, internal: _internal));
    if (mounted) {
      _input.clear();
      setState(() => _sending = false);
    }
  }

  Future<void> _close() async {
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Close this ticket?'),
        content: TextField(
          controller: note,
          maxLines: 3,
          decoration: const InputDecoration(hintText: 'Closing message to the user (optional)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Close ticket')),
        ],
      ),
    );
    final text = note.text.trim();
    note.dispose();
    if (ok == true) await _act(() => _repo.close(widget.reference, message: text.isEmpty ? null : text), done: 'Ticket closed');
  }

  @override
  Widget build(BuildContext context) {
    final t = _ticket;
    final s = t?.summary;
    final closed = s?.isClosed ?? false;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        titleSpacing: 0,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s?.fromName ?? 'Ticket', style: AppText.h3, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text('${widget.reference}${s != null ? ' · ${s.fromRole == 'driver' ? 'Driver' : 'Rider'}' : ''}', style: AppText.caption),
        ]),
        actions: [
          if (t != null)
            PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'claim':
                    _act(() => _repo.claim(widget.reference), done: 'Assigned to you');
                  case 'close':
                    _close();
                  case 'reopen':
                    _act(() => _repo.reopen(widget.reference), done: 'Ticket reopened');
                }
              },
              itemBuilder: (_) => [
                if (!closed) const PopupMenuItem(value: 'claim', child: Text('Assign to me')),
                if (!closed) const PopupMenuItem(value: 'close', child: Text('Close ticket')),
                if (closed) const PopupMenuItem(value: 'reopen', child: Text('Reopen ticket')),
              ],
            ),
        ],
      ),
      body: t == null
          ? (_error != null
              ? EmptyState(icon: Icons.error_outline_rounded, title: 'Could not load ticket', message: errorMessage(_error!), actionLabel: 'Try again', onAction: _load)
              : const LoadingView())
          : Column(children: [
              Container(
                width: double.infinity,
                color: AppColors.surface,
                padding: const EdgeInsets.fromLTRB(AppSpace.md, AppSpace.sm, AppSpace.md, AppSpace.sm),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s!.subject, style: AppText.title),
                  const SizedBox(height: 4),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    StatusChip(label: s.category.replaceAll('_', ' '), dense: true),
                    StatusChip(label: s.status.replaceAll('_', ' '), tone: closed ? StatusTone.success : (s.waitingForSupport ? StatusTone.warning : StatusTone.info), dense: true),
                    if (s.assignee != null) StatusChip(label: s.assignee!, icon: Icons.person_outline_rounded, dense: true),
                    if (t.userPhone != null) StatusChip(label: t.userPhone!, icon: Icons.phone_outlined, dense: true),
                    if (t.tripId != null) const StatusChip(label: 'Trip attached', icon: Icons.route_rounded, dense: true),
                  ]),
                ]),
              ),
              Expanded(
                child: ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(AppSpace.md),
                  itemCount: t.messages.length,
                  itemBuilder: (_, i) => _Bubble(m: t.messages[i], userName: s.fromName),
                ),
              ),
              if (closed)
                Container(
                  width: double.infinity,
                  color: AppColors.successSoft,
                  padding: const EdgeInsets.all(AppSpace.md),
                  child: Row(children: [
                    const Icon(Icons.check_circle_rounded, color: AppColors.success),
                    const SizedBox(width: AppSpace.sm),
                    const Expanded(child: Text('This ticket is closed.')),
                    TextButton(onPressed: () => _act(() => _repo.reopen(widget.reference), done: 'Ticket reopened'), child: const Text('Reopen')),
                  ]),
                )
              else
                SafeArea(
                  top: false,
                  child: Container(
                    color: AppColors.surface,
                    padding: const EdgeInsets.fromLTRB(AppSpace.sm, AppSpace.xs, AppSpace.sm, AppSpace.sm),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Row(children: [
                        FilterChip(
                          label: const Text('Internal note'),
                          selected: _internal,
                          onSelected: (v) => setState(() => _internal = v),
                          visualDensity: VisualDensity.compact,
                        ),
                        const Spacer(),
                        TextButton.icon(onPressed: _close, icon: const Icon(Icons.task_alt_rounded, size: 18), label: const Text('Close ticket')),
                      ]),
                      Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey('staff-reply'),
                            controller: _input,
                            minLines: 1,
                            maxLines: 5,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: InputDecoration(hintText: _internal ? 'Note for the team (user won’t see it)' : 'Reply to ${s.fromName ?? 'the user'}…'),
                          ),
                        ),
                        const SizedBox(width: AppSpace.xs),
                        IconButton.filled(
                          style: IconButton.styleFrom(backgroundColor: AppColors.crimson),
                          onPressed: _sending ? null : _send,
                          icon: _sending
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                              : const Icon(Icons.send_rounded, color: Colors.white),
                        ),
                      ]),
                    ]),
                  ),
                ),
            ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.m, this.userName});
  final StaffTicketMessage m;
  final String? userName;

  @override
  Widget build(BuildContext context) {
    final mine = m.fromSupport;
    final bg = m.internal ? const Color(0xFFF1F1F4) : (mine ? AppColors.crimson : AppColors.surface);
    final fg = mine && !m.internal ? Colors.white : AppColors.ink;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
        margin: const EdgeInsets.only(bottom: AppSpace.sm),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: mine && !m.internal ? AppColors.crimson : AppColors.line),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(mine ? 16 : 4),
            bottomRight: Radius.circular(mine ? 4 : 16),
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            '${m.internal ? '🔒 Internal · ' : ''}${mine ? (m.agent ?? 'Support') : (userName ?? 'User')} · ${formatTime(m.createdAt)}',
            style: AppText.caption.copyWith(color: fg.withValues(alpha: 0.75), fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 3),
          Text(m.body, style: AppText.body.copyWith(color: fg)),
        ]),
      ),
    );
  }
}
