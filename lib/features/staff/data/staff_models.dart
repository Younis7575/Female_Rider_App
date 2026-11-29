import '../../../core/network/json.dart';

/// Customer-support agent signed in to the app.
class StaffUser {
  const StaffUser({required this.id, required this.name, required this.email});
  final int id;
  final String name;
  final String email;

  factory StaffUser.fromJson(Json j) => StaffUser(id: asInt(j['id']), name: asString(j['name'], 'Support'), email: asString(j['email']));
}

class StaffTicketSummary {
  const StaffTicketSummary({
    required this.id,
    required this.subject,
    required this.category,
    required this.priority,
    required this.status,
    this.fromName,
    required this.fromRole,
    this.assignee,
    this.lastMessage,
    this.lastFrom,
    this.updatedAt,
  });
  final String id;
  final String subject;
  final String category;
  final String priority;
  final String status;
  final String? fromName;
  final String fromRole;
  final String? assignee;
  final String? lastMessage;
  final String? lastFrom;
  final DateTime? updatedAt;

  bool get waitingForSupport => status == 'open';
  bool get isClosed => status == 'closed' || status == 'resolved';

  factory StaffTicketSummary.fromJson(Json j) {
    final last = asMapOrNull(j['last_message']);
    final from = asMap(j['from']);
    return StaffTicketSummary(
      id: asString(j['id']),
      subject: asString(j['subject']),
      category: asString(j['category'], 'general'),
      priority: asString(j['priority'], 'normal'),
      status: asString(j['status'], 'open'),
      fromName: asStringOrNull(from['name']),
      fromRole: asString(from['role'], 'rider'),
      assignee: asStringOrNull(j['assignee']),
      lastMessage: last == null ? null : asStringOrNull(last['body']),
      lastFrom: last == null ? null : asStringOrNull(last['from']),
      updatedAt: asDate(j['updated_at']),
    );
  }
}

class StaffTicketMessage {
  const StaffTicketMessage({required this.id, required this.fromSupport, this.agent, required this.internal, required this.body, this.createdAt});
  final int id;
  final bool fromSupport;
  final String? agent;
  final bool internal;
  final String body;
  final DateTime? createdAt;

  factory StaffTicketMessage.fromJson(Json j) => StaffTicketMessage(
    id: asInt(j['id']),
    fromSupport: asString(j['from']) == 'support',
    agent: asStringOrNull(j['agent']),
    internal: asBool(j['internal']),
    body: asString(j['body']),
    createdAt: asDate(j['created_at']),
  );
}

class StaffTicket {
  const StaffTicket({required this.summary, this.userPhone, this.userEmail, this.tripId, required this.messages});
  final StaffTicketSummary summary;
  final String? userPhone;
  final String? userEmail;
  final String? tripId;
  final List<StaffTicketMessage> messages;

  factory StaffTicket.fromJson(Json j) {
    final u = asMap(j['user']);
    return StaffTicket(
      summary: StaffTicketSummary.fromJson(j),
      userPhone: asStringOrNull(u['phone']),
      userEmail: asStringOrNull(u['email']),
      tripId: asStringOrNull(j['trip_id']),
      messages: asListOf(j['messages'], StaffTicketMessage.fromJson),
    );
  }
}

class StaffInbox {
  const StaffInbox({required this.items, required this.open, required this.unanswered, required this.mine});
  final List<StaffTicketSummary> items;
  final int open;
  final int unanswered;
  final int mine;

  factory StaffInbox.fromJson(Json j) {
    final c = asMap(j['counts']);
    return StaffInbox(
      items: asListOf(j['items'], StaffTicketSummary.fromJson),
      open: asInt(c['open']),
      unanswered: asInt(c['unanswered']),
      mine: asInt(c['mine']),
    );
  }
}
