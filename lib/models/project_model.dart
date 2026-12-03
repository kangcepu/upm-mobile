import 'package:flutter/foundation.dart';
import 'package:upm/constants/sync_status.dart';

export 'package:upm/constants/sync_status.dart';

class Project {
  final int id;
  final int? serverId;
  final int loggedUserId;
  final String name;
  final String ticketPrefix;
  final String? description;
  final int ownerId;
  final int statusId;
  final String type;
  final String statusType;
  final List<ProjectMember>? members;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? lastSyncedAt;
  final bool isSynced;
  final SyncStatus syncStatus;

  Project({
    required this.id,
    this.serverId,
    required this.loggedUserId,
    required this.name,
    required this.ticketPrefix,
    this.description,
    required this.ownerId,
    this.statusId = 1,
    this.type = 'Kanban',
    this.statusType = 'Default',
    this.members,
    required this.createdAt,
    required this.updatedAt,
    this.lastSyncedAt,
    this.isSynced = false,
    this.syncStatus = SyncStatus.pending,
  });

  List<ProjectMember>? get users => members;

  factory Project.fromApiJson(Map<String, dynamic> json, int loggedUserId) {
    debugPrint('📁 Parsing Project from API: ${json['name']}');
    
    List<ProjectMember>? membersList;
    if (json['users'] != null && json['users'] is List) {
      try {
        membersList = (json['users'] as List)
            .map((userJson) => ProjectMember.fromApiJson(userJson))
            .toList();
        debugPrint('✅ Parsed ${membersList.length} members');
      } catch (e) {
        debugPrint('❌ Error parsing members: $e');
      }
    }

    return Project(
      id: 0,
      serverId: json['id'],
      loggedUserId: loggedUserId,
      name: json['name'] ?? '',
      ticketPrefix: json['ticket_prefix'] ?? json['prefix'] ?? '',
      description: json['description'],
      ownerId: json['owner_id'] ?? loggedUserId,
      statusId: json['status_id'] ?? 1,
      type: json['type'] ?? 'Kanban',
      statusType: json['status_type'] ?? 'Default',
      members: membersList,
      createdAt: json['created_at'] != null 
          ? DateTime.parse(json['created_at'])
          : DateTime.now(),
      updatedAt: json['updated_at'] != null 
          ? DateTime.parse(json['updated_at'])
          : DateTime.now(),
      lastSyncedAt: DateTime.now(),
      isSynced: true,
      syncStatus: SyncStatus.synced,
    );
  }

  factory Project.fromDatabase(Map<String, dynamic> db) {
    return Project(
      id: db['id'],
      serverId: db['server_id'],
      loggedUserId: db['logged_user_id'],
      name: db['name'],
      ticketPrefix: db['ticket_prefix'],
      description: db['description'],
      ownerId: db['owner_id'],
      statusId: db['status_id'] ?? 1,
      type: db['type'] ?? 'Kanban',
      statusType: db['status_type'] ?? 'Default',
      members: null,
      createdAt: DateTime.parse(db['created_at']),
      updatedAt: DateTime.parse(db['updated_at']),
      lastSyncedAt: db['last_synced_at'] != null 
          ? DateTime.parse(db['last_synced_at'])
          : null,
      isSynced: db['is_synced'] == 1 || db['is_synced'] == '1',
      syncStatus: stringToSyncStatus(db['sync_status'] ?? 'pending'),
    );
  }

  Map<String, dynamic> toDatabase() {
    return {
      if (id != 0) 'id': id,
      'server_id': serverId,
      'logged_user_id': loggedUserId,
      'name': name,
      'ticket_prefix': ticketPrefix,
      'description': description,
      'owner_id': ownerId,
      'status_id': statusId,
      'type': type,
      'status_type': statusType,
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
      'prefix': ticketPrefix,
      'description': description,
      'owner_id': ownerId,
      'status_id': statusId,
      'type': type,
      'status_type': statusType,
      if (members != null) 
        'user_ids': members!.map((m) => m.userServerId).toList(),
      if (members != null && members!.isNotEmpty)
        'user_role': members!.first.role,
    };
  }

  Project copyWith({
    int? id,
    int? serverId,
    int? loggedUserId,
    String? name,
    String? ticketPrefix,
    String? description,
    int? ownerId,
    int? statusId,
    String? type,
    String? statusType,
    List<ProjectMember>? members,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastSyncedAt,
    bool? isSynced,
    SyncStatus? syncStatus,
  }) {
    return Project(
      id: id ?? this.id,
      serverId: serverId ?? this.serverId,
      loggedUserId: loggedUserId ?? this.loggedUserId,
      name: name ?? this.name,
      ticketPrefix: ticketPrefix ?? this.ticketPrefix,
      description: description ?? this.description,
      ownerId: ownerId ?? this.ownerId,
      statusId: statusId ?? this.statusId,
      type: type ?? this.type,
      statusType: statusType ?? this.statusType,
      members: members ?? this.members,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isSynced: isSynced ?? this.isSynced,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }

  bool get needsSync => !isSynced || syncStatus == SyncStatus.pending || syncStatus == SyncStatus.error;
  bool get isOfflineOnly => serverId == null;
  
  String get statusDisplay {
    switch (syncStatus) {
      case SyncStatus.pending:
        return '⏳ Pending';
      case SyncStatus.syncing:
        return '🔄 Syncing';
      case SyncStatus.synced:
        return '✅ Synced';
      case SyncStatus.conflict:
        return '⚠️ Conflict';
      case SyncStatus.error:
        return '❌ Error';
    }
  }
}

class ProjectMember {
  final int id;
  final int projectId;
  final int userServerId;
  final String role;
  final String? userName;
  final String? userEmail;
  final DateTime createdAt;

  ProjectMember({
    required this.id,
    required this.projectId,
    required this.userServerId,
    required this.role,
    this.userName,
    this.userEmail,
    required this.createdAt,
  });

  String? get name => userName;
  String? get email => userEmail;

  factory ProjectMember.fromApiJson(Map<String, dynamic> json) {
    String memberRole = 'employee';
    if (json['pivot'] != null && json['pivot']['role'] != null) {
      memberRole = json['pivot']['role'];
    } else if (json['role'] != null) {
      memberRole = json['role'];
    }

    return ProjectMember(
      id: 0,
      projectId: 0,
      userServerId: json['id'],
      role: memberRole,
      userName: json['name'],
      userEmail: json['email'],
      createdAt: DateTime.now(),
    );
  }

  factory ProjectMember.fromDatabase(Map<String, dynamic> db) {
    return ProjectMember(
      id: db['id'],
      projectId: db['project_id'],
      userServerId: db['user_server_id'],
      role: db['role'] ?? 'employee',
      userName: null,
      userEmail: null,
      createdAt: DateTime.parse(db['created_at']),
    );
  }

  Map<String, dynamic> toDatabase() {
    return {
      if (id != 0) 'id': id,
      'project_id': projectId,
      'user_server_id': userServerId,
      'role': role,
      'created_at': createdAt.toIso8601String(),
    };
  }

  ProjectMember copyWith({
    int? id,
    int? projectId,
    int? userServerId,
    String? role,
    String? userName,
    String? userEmail,
    DateTime? createdAt,
  }) {
    return ProjectMember(
      id: id ?? this.id,
      projectId: projectId ?? this.projectId,
      userServerId: userServerId ?? this.userServerId,
      role: role ?? this.role,
      userName: userName ?? this.userName,
      userEmail: userEmail ?? this.userEmail,
      createdAt: createdAt ?? this.createdAt,
    );
  }
}