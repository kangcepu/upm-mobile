class NotificationItem {
  final String id;
  final String source;
  final String type;
  final String kind;
  final String title;
  final String body;
  final String? actionLabel;
  final String? actionUrl;
  final String? appPath;
  final bool isRead;
  final DateTime? readAt;
  final DateTime? createdAt;
  final String? createdAtHuman;
  final DateTime? activityAt;
  final String? subjectType;
  final int? subjectId;
  final Map<String, dynamic>? subject;

  const NotificationItem({
    required this.id,
    required this.source,
    required this.type,
    required this.kind,
    required this.title,
    required this.body,
    this.actionLabel,
    this.actionUrl,
    this.appPath,
    required this.isRead,
    this.readAt,
    this.createdAt,
    this.createdAtHuman,
    this.activityAt,
    this.subjectType,
    this.subjectId,
    this.subject,
  });

  factory NotificationItem.fromJson(Map<String, dynamic> json) {
    return NotificationItem(
      id: (json['id'] ?? '').toString(),
      source: (json['source'] ?? 'notification').toString(),
      type: (json['type'] ?? '').toString(),
      kind: (json['kind'] ?? 'general').toString(),
      title: (json['title'] ?? 'Notification').toString(),
      body: (json['body'] ?? '').toString(),
      actionLabel: json['action_label']?.toString(),
      actionUrl: json['action_url']?.toString(),
      appPath: json['app_path']?.toString(),
      isRead: json['is_read'] == true,
      readAt: _tryParseDate(json['read_at']),
      createdAt: _tryParseDate(json['created_at']),
      createdAtHuman: json['created_at_human']?.toString(),
      activityAt: _tryParseDate(json['activity_at']),
      subjectType: json['subject_type']?.toString(),
      subjectId: _tryParseInt(json['subject_id']),
      subject: json['subject'] is Map
          ? Map<String, dynamic>.from(json['subject'] as Map)
          : null,
    );
  }

  NotificationItem copyWith({
    String? id,
    String? source,
    String? type,
    String? kind,
    String? title,
    String? body,
    String? actionLabel,
    String? actionUrl,
    String? appPath,
    bool? isRead,
    DateTime? readAt,
    DateTime? createdAt,
    String? createdAtHuman,
    DateTime? activityAt,
    String? subjectType,
    int? subjectId,
    Map<String, dynamic>? subject,
  }) {
    return NotificationItem(
      id: id ?? this.id,
      source: source ?? this.source,
      type: type ?? this.type,
      kind: kind ?? this.kind,
      title: title ?? this.title,
      body: body ?? this.body,
      actionLabel: actionLabel ?? this.actionLabel,
      actionUrl: actionUrl ?? this.actionUrl,
      appPath: appPath ?? this.appPath,
      isRead: isRead ?? this.isRead,
      readAt: readAt ?? this.readAt,
      createdAt: createdAt ?? this.createdAt,
      createdAtHuman: createdAtHuman ?? this.createdAtHuman,
      activityAt: activityAt ?? this.activityAt,
      subjectType: subjectType ?? this.subjectType,
      subjectId: subjectId ?? this.subjectId,
      subject: subject ?? this.subject,
    );
  }

  String? get subjectName => subject?['name']?.toString();
  String? get subjectCode => subject?['code']?.toString();
  String? get projectName {
    final project = subject?['project'];
    if (project is Map) {
      return project['name']?.toString();
    }
    return null;
  }

  bool get canOpenTicket {
    if (subjectType == 'ticket' && subjectId != null) return true;
    final path = appPath ?? '';
    return RegExp(r'/tickets/\d+').hasMatch(path);
  }

  int? get ticketServerId {
    if (subjectType == 'ticket' && subjectId != null) return subjectId;
    final path = appPath ?? '';
    final match = RegExp(r'/tickets/(\d+)').firstMatch(path);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static DateTime? _tryParseDate(dynamic value) {
    if (value == null) return null;
    final raw = value.toString().trim();
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static int? _tryParseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }
}
