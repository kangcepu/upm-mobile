import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'project_model.dart';

DateTime _parseDate(dynamic dateValue, DateTime fallback) {
  if (dateValue == null) return fallback;

  final dateStr = dateValue.toString().trim();

  // ✅ Handle relative time format (e.g., "5 minutes ago", "2 hours ago")
  if (dateStr.contains('ago')) {
    try {
      final now = DateTime.now();

      // Extract number and unit
      final parts = dateStr.toLowerCase().split(' ');
      if (parts.length >= 3) {
        final value = int.tryParse(parts[0]) ?? 0;
        final unit = parts[1];

        if (unit.startsWith('second')) {
          return now.subtract(Duration(seconds: value));
        } else if (unit.startsWith('minute')) {
          return now.subtract(Duration(minutes: value));
        } else if (unit.startsWith('hour')) {
          return now.subtract(Duration(hours: value));
        } else if (unit.startsWith('day')) {
          return now.subtract(Duration(days: value));
        } else if (unit.startsWith('week')) {
          return now.subtract(Duration(days: value * 7));
        } else if (unit.startsWith('month')) {
          return now.subtract(Duration(days: value * 30));
        } else if (unit.startsWith('year')) {
          return now.subtract(Duration(days: value * 365));
        }
      }

      // If "just now" or similar
      if (dateStr.contains('just now') || dateStr == 'now') {
        return now;
      }

      debugPrint(
          '⚠️ Could not parse relative time: "$dateStr", using fallback');
      return fallback;
    } catch (e) {
      debugPrint('⚠️ Error parsing relative time "$dateStr": $e');
      return fallback;
    }
  }

  // ✅ Handle ISO 8601 format (standard datetime)
  try {
    final parsed = DateTime.parse(dateStr);
    return parsed.isUtc ? parsed.toLocal() : parsed;
  } catch (e) {
    debugPrint('⚠️ Failed to parse date "$dateStr", using fallback');
    return fallback;
  }
}

DateTime? _parseOptionalDate(dynamic dateValue) {
  if (dateValue == null) return null;

  final dateStr = dateValue.toString().trim();
  if (dateStr.isEmpty || dateStr.toLowerCase() == 'null') return null;

  // Keep support for relative formats if backend ever returns them.
  if (dateStr.contains('ago') ||
      dateStr == 'now' ||
      dateStr.contains('just now')) {
    return _parseDate(dateStr, DateTime.now());
  }

  try {
    final parsed = DateTime.parse(dateStr);
    return parsed.isUtc ? parsed.toLocal() : parsed;
  } catch (e) {
    debugPrint(
        'Warning: Failed to parse optional date "$dateStr", ignoring value');
    return null;
  }
}

class Ticket {
  final int id;
  final int? serverId;
  final int loggedUserId;
  final int projectId;
  final String name;
  final String? content;
  final int ownerId;
  final int? priorityId;
  final String? priorityName;
  final int? statusId;
  final String? statusName;
  final int? typeId;
  final String? typeName;
  final DateTime? estimation;
  final List<TicketResponsibleUser>? responsibleUsers;
  final List<Comment>? comments;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastSyncedAt;
  final bool isSynced;
  final SyncStatus syncStatus;

  Ticket({
    required this.id,
    this.serverId,
    required this.loggedUserId,
    required this.projectId,
    required this.name,
    this.content,
    required this.ownerId,
    this.priorityId,
    this.priorityName,
    this.statusId,
    this.statusName,
    this.typeId,
    this.typeName,
    this.estimation,
    this.responsibleUsers,
    this.comments,
    required this.createdAt,
    required this.updatedAt,
    this.lastSyncedAt,
    this.isSynced = false,
    this.syncStatus = SyncStatus.pending,
  });

  factory Ticket.fromApiJson(
      Map<String, dynamic> json, int loggedUserId, int localProjectId) {
    int? priorityId;
    String? priorityName;
    if (json['priority'] != null) {
      if (json['priority'] is Map) {
        priorityId = json['priority']['id'];
        priorityName = json['priority']['name'];
      } else if (json['priority'] is String) {
        priorityName = json['priority'];
      }
    }

    int? statusId;
    String? statusName;
    if (json['status'] != null) {
      if (json['status'] is Map) {
        statusId = json['status']['id'];
        statusName = json['status']['name'];
      } else if (json['status'] is String) {
        statusName = json['status'];
      }
    }

    int? typeId;
    String? typeName;
    if (json['type'] != null) {
      if (json['type'] is Map) {
        typeId = json['type']['id'];
        typeName = json['type']['name'];
      } else if (json['type'] is String) {
        typeName = json['type'];
      }
    }

    List<TicketResponsibleUser>? responsibleList;
    if (json['responsible_users'] != null &&
        json['responsible_users'] is List) {
      responsibleList = (json['responsible_users'] as List)
          .map((user) => TicketResponsibleUser.fromApiJson(user))
          .toList();
    }

    List<Comment>? commentList;
    if (json['comments'] != null && json['comments'] is List) {
      commentList = (json['comments'] as List)
          .map((comment) => Comment.fromApiJson(comment, loggedUserId))
          .toList();
    }

    // ✅ FIX: Parse serverId from API
    final serverIdFromApi = json['id'] is int
        ? json['id']
        : (json['id'] != null ? int.parse(json['id'].toString()) : null);

    final estimationRaw = json['estimation'] ??
        json['deadline'] ??
        json['due_date'] ??
        json['due_at'] ??
        json['dueDate'];

    return Ticket(
      id: serverIdFromApi ??
          0, // ✅ FIX: Use serverId as initial ID (will be replaced on DB insert)
      serverId: serverIdFromApi,
      loggedUserId: loggedUserId,
      projectId: localProjectId,
      name: json['name'] ?? json['title'] ?? '',
      content: json['content'] ?? json['description'],
      ownerId: json['owner_id'] ?? loggedUserId,
      priorityId: priorityId,
      priorityName: priorityName,
      statusId: statusId,
      statusName: statusName ?? 'Todo',
      typeId: typeId,
      typeName: typeName,
      estimation: _parseOptionalDate(estimationRaw),
      responsibleUsers: responsibleList,
      comments: commentList,
      createdAt: _parseDate(json['created_at'], DateTime.now()),
      updatedAt: _parseDate(json['updated_at'], DateTime.now()),
      lastSyncedAt: DateTime.now(),
      isSynced: true,
      syncStatus: SyncStatus.synced,
    );
  }

  factory Ticket.fromDatabase(Map<String, dynamic> db) {
    return Ticket(
      id: db['id'],
      serverId: db['server_id'],
      loggedUserId: db['logged_user_id'],
      projectId: db['project_id'],
      name: db['name'],
      content: db['content'],
      ownerId: db['owner_id'],
      priorityId: db['priority_id'],
      priorityName: db['priority_name'],
      statusId: db['status_id'],
      statusName: db['status_name'] ?? 'Todo',
      typeId: db['type_id'],
      typeName: db['type_name'],
      estimation: _parseOptionalDate(db['estimation']),
      responsibleUsers: null, // Will be loaded separately
      comments: null, // Will be loaded separately
      createdAt: DateTime.parse(db['created_at']),
      updatedAt: DateTime.parse(db['updated_at']),
      lastSyncedAt: db['last_synced_at'] != null
          ? DateTime.parse(db['last_synced_at'])
          : null,
      isSynced: db['is_synced'] == 1,
      syncStatus: stringToSyncStatus(db['sync_status'] ?? 'pending'),
    );
  }

  Map<String, dynamic> toDatabase() {
    return {
      if (id != 0) 'id': id,
      'server_id': serverId,
      'logged_user_id': loggedUserId,
      'project_id': projectId,
      'name': name,
      'content': content,
      'owner_id': ownerId,
      'priority_id': priorityId,
      'priority_name': priorityName,
      'status_id': statusId,
      'status_name': statusName,
      'type_id': typeId,
      'type_name': typeName,
      'estimation': estimation?.toIso8601String(),
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'last_synced_at': lastSyncedAt?.toIso8601String(),
      'is_synced': isSynced ? 1 : 0,
      'sync_status': syncStatusToString(syncStatus),
    };
  }

  Map<String, dynamic> toApiJson() {
    return {
      if (serverId != null) 'id': serverId,
      'name': name,
      'content': content,
      'priority': priorityName,
      'type': typeName,
      'estimation': estimation?.toIso8601String(),
      if (responsibleUsers != null)
        'responsible_user_ids':
            responsibleUsers!.map((r) => r.userServerId).toList(),
    };
  }

  Ticket copyWith({
    int? id,
    int? serverId,
    int? loggedUserId,
    int? projectId,
    String? name,
    String? content,
    int? ownerId,
    int? priorityId,
    String? priorityName,
    int? statusId,
    String? statusName,
    int? typeId,
    String? typeName,
    DateTime? estimation,
    List<TicketResponsibleUser>? responsibleUsers,
    List<Comment>? comments,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastSyncedAt,
    bool? isSynced,
    SyncStatus? syncStatus,
  }) {
    return Ticket(
      id: id ?? this.id,
      serverId: serverId ?? this.serverId,
      loggedUserId: loggedUserId ?? this.loggedUserId,
      projectId: projectId ?? this.projectId,
      name: name ?? this.name,
      content: content ?? this.content,
      ownerId: ownerId ?? this.ownerId,
      priorityId: priorityId ?? this.priorityId,
      priorityName: priorityName ?? this.priorityName,
      statusId: statusId ?? this.statusId,
      statusName: statusName ?? this.statusName,
      typeId: typeId ?? this.typeId,
      typeName: typeName ?? this.typeName,
      estimation: estimation ?? this.estimation,
      responsibleUsers: responsibleUsers ?? this.responsibleUsers,
      comments: comments ?? this.comments,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isSynced: isSynced ?? this.isSynced,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  bool get needsSync =>
      !isSynced ||
      syncStatus == SyncStatus.pending ||
      syncStatus == SyncStatus.error;
  bool get isOfflineOnly => serverId == null;

  String get title => name;
  String? get description => content;
  DateTime? get deadline => estimation;
  String get priority => priorityName ?? 'Normal';
  String get status => statusName ?? 'To Do';
  String get type => typeName ?? 'Task';
  bool get isLocal => serverId == null;
  List<int>? get responsibleUserIds =>
      responsibleUsers?.map((u) => u.userServerId).toList();

  Color get priorityColor {
    switch (priorityName?.toLowerCase()) {
      case 'high':
      case 'urgent':
        return const Color(0xFFF56565);
      case 'medium':
      case 'normal':
        return const Color(0xFFED8936);
      case 'low':
        return const Color(0xFF4299E1);
      default:
        return const Color(0xFFA0AEC0);
    }
  }

  Color get statusColor {
    switch (statusName?.toLowerCase()) {
      case 'done':
      case 'completed':
        return const Color(0xFF48BB78);
      case 'in progress':
      case 'in_progress':
      case 'progress':
        return const Color(0xFFED8936);
      case 'todo':
      case 'to do':
      case 'pending':
        return const Color(0xFF4299E1);
      default:
        return const Color(0xFFA0AEC0);
    }
  }

  String get deadlineText {
    if (estimation == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final ticketDate =
        DateTime(estimation!.year, estimation!.month, estimation!.day);

    if (ticketDate.isBefore(today)) return 'Overdue';
    if (ticketDate.isAtSameMomentAs(today)) return 'Today';
    if (ticketDate.isAtSameMomentAs(tomorrow)) return 'Tomorrow';

    final difference = ticketDate.difference(today).inDays;
    if (difference <= 7) return '$difference days';
    return DateFormat('MMM d').format(estimation!);
  }

  bool get isOverdue {
    if (estimation == null) return false;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final ticketDate =
        DateTime(estimation!.year, estimation!.month, estimation!.day);
    return ticketDate.isBefore(today);
  }
}

class TicketResponsibleUser {
  final int id;
  final int ticketId;
  final int userServerId;
  final String? userName;
  final String? userEmail;
  final DateTime createdAt;

  TicketResponsibleUser({
    required this.id,
    required this.ticketId,
    required this.userServerId,
    this.userName,
    this.userEmail,
    required this.createdAt,
  });

  factory TicketResponsibleUser.fromApiJson(Map<String, dynamic> json) {
    return TicketResponsibleUser(
      id: 0,
      ticketId: 0,
      userServerId: json['id'],
      userName: json['name'],
      userEmail: json['email'],
      createdAt: DateTime.now(),
    );
  }

  factory TicketResponsibleUser.fromDatabase(Map<String, dynamic> db) {
    return TicketResponsibleUser(
      id: db['id'],
      ticketId: db['ticket_id'],
      userServerId: db['user_server_id'],
      userName: null,
      userEmail: null,
      createdAt: DateTime.parse(db['created_at']),
    );
  }

  Map<String, dynamic> toDatabase() {
    return {
      if (id != 0) 'id': id,
      'ticket_id': ticketId,
      'user_server_id': userServerId,
      'created_at': createdAt.toIso8601String(),
    };
  }

  TicketResponsibleUser copyWith({
    int? id,
    int? ticketId,
    int? userServerId,
    String? userName,
    String? userEmail,
    DateTime? createdAt,
  }) {
    return TicketResponsibleUser(
      id: id ?? this.id,
      ticketId: ticketId ?? this.ticketId,
      userServerId: userServerId ?? this.userServerId,
      userName: userName ?? this.userName,
      userEmail: userEmail ?? this.userEmail,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}

class Comment {
  final int id;
  final int? serverId;
  final int loggedUserId;
  final int ticketId;
  final String content;
  final String? imagePath;
  final String? localImagePath;
  final int authorServerId;
  final String? authorName;
  final String? authorEmail;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastSyncedAt;
  final bool isSynced;
  final SyncStatus syncStatus;

  Comment({
    required this.id,
    this.serverId,
    required this.loggedUserId,
    required this.ticketId,
    required this.content,
    this.imagePath,
    this.localImagePath,
    required this.authorServerId,
    this.authorName,
    this.authorEmail,
    required this.createdAt,
    required this.updatedAt,
    this.lastSyncedAt,
    this.isSynced = false,
    this.syncStatus = SyncStatus.pending,
  });

  factory Comment.fromApiJson(Map<String, dynamic> json, int loggedUserId) {
    debugPrint('📝 Parsing comment from API:');
    debugPrint('   Keys: ${json.keys.toList()}');

    int authorId = loggedUserId;
    String? authorName;
    String? authorEmail;

    if (json['user'] != null && json['user'] is Map) {
      authorId = json['user']['id'];
      authorName = json['user']['name'];
      authorEmail = json['user']['email'];
      debugPrint('   ✅ Found nested user: $authorName');
    } else if (json.containsKey('user_name')) {
      if (json['user_id'] != null) {
        authorId = json['user_id'];
      }
      authorName = json['user_name'];
      authorEmail = json['user_email'];
      debugPrint('   ✅ Found flat user: $authorName');
    } else {
      debugPrint('   ⚠️ No user info in comment JSON!');
    }

    return Comment(
      id: 0,
      serverId: json['id'],
      loggedUserId: loggedUserId,
      ticketId: 0,
      content: json['content'] ?? '',
      imagePath: json['image_path'],
      localImagePath: null,
      authorServerId: authorId,
      authorName: authorName,
      authorEmail: authorEmail,
      createdAt: _parseDate(json['created_at'], DateTime.now()),
      updatedAt: _parseDate(json['updated_at'], DateTime.now()),
      lastSyncedAt: DateTime.now(),
      isSynced: true,
      syncStatus: SyncStatus.synced,
    );
  }

  factory Comment.fromDatabase(Map<String, dynamic> db) {
    return Comment(
      id: db['id'],
      serverId: db['server_id'],
      loggedUserId: db['logged_user_id'],
      ticketId: db['ticket_id'],
      content: db['content'],
      imagePath: db['image_path'],
      localImagePath: db['local_image_path'],
      authorServerId: db['author_server_id'],
      authorName: db['author_name'],
      authorEmail: db['author_email'],
      createdAt: DateTime.parse(db['created_at']),
      updatedAt: DateTime.parse(db['updated_at']),
      lastSyncedAt: db['last_synced_at'] != null
          ? DateTime.parse(db['last_synced_at'])
          : null,
      isSynced: db['is_synced'] == 1,
      syncStatus: stringToSyncStatus(db['sync_status'] ?? 'pending'),
    );
  }

  Map<String, dynamic> toDatabase() {
    return {
      if (id != 0) 'id': id,
      'server_id': serverId,
      'logged_user_id': loggedUserId,
      'ticket_id': ticketId,
      'content': content,
      'image_path': imagePath,
      'local_image_path': localImagePath,
      'author_server_id': authorServerId,
      'author_name': authorName,
      'author_email': authorEmail,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
      'last_synced_at': lastSyncedAt?.toIso8601String(),
      'is_synced': isSynced ? 1 : 0,
      'sync_status': syncStatusToString(syncStatus),
    };
  }

  Map<String, dynamic> toApiJson() {
    return {
      'content': content,
      if (localImagePath != null) 'has_image': true,
    };
  }

  Comment copyWith({
    int? id,
    int? serverId,
    int? loggedUserId,
    int? ticketId,
    String? content,
    String? imagePath,
    String? localImagePath,
    int? authorServerId,
    String? authorName,
    String? authorEmail,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastSyncedAt,
    bool? isSynced,
    SyncStatus? syncStatus,
  }) {
    return Comment(
      id: id ?? this.id,
      serverId: serverId ?? this.serverId,
      loggedUserId: loggedUserId ?? this.loggedUserId,
      ticketId: ticketId ?? this.ticketId,
      content: content ?? this.content,
      imagePath: imagePath ?? this.imagePath,
      localImagePath: localImagePath ?? this.localImagePath,
      authorServerId: authorServerId ?? this.authorServerId,
      authorName: authorName ?? this.authorName,
      authorEmail: authorEmail ?? this.authorEmail,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isSynced: isSynced ?? this.isSynced,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  bool get needsSync =>
      !isSynced ||
      syncStatus == SyncStatus.pending ||
      syncStatus == SyncStatus.error;
  bool get isOfflineOnly => serverId == null;
  bool get hasLocalImage =>
      localImagePath != null && localImagePath!.isNotEmpty;

  int get authorId => authorServerId;
  String get userName => authorName ?? 'Unknown User';
  String? get imageUrl => imagePath;
}
