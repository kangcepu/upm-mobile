import 'project_model.dart'
    show SyncStatus, stringToSyncStatus, syncStatusToString;

class ContentPlannerItem {
  final int id; // local id
  final int? serverId;
  final int loggedUserId;
  final int projectId;
  final String? projectName;
  final int? ownerId;
  final String? ownerName;
  final String title;
  final String? channel;
  final String status;
  final DateTime plannedFor;
  final DateTime? publishedAt;
  final String? content;
  final String? caption;
  final String? resultNote;
  final String? contentLink;
  final String? assetLink;
  final String? thumbnailPath;
  final String? thumbnailUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastSyncedAt;
  final bool isSynced;
  final SyncStatus syncStatus;

  ContentPlannerItem({
    required this.id,
    this.serverId,
    required this.loggedUserId,
    required this.projectId,
    required this.title,
    required this.status,
    required this.plannedFor,
    this.projectName,
    this.ownerId,
    this.ownerName,
    this.channel,
    this.publishedAt,
    this.content,
    this.caption,
    this.resultNote,
    this.contentLink,
    this.assetLink,
    this.thumbnailPath,
    this.thumbnailUrl,
    this.createdAt,
    this.updatedAt,
    this.lastSyncedAt,
    this.isSynced = false,
    this.syncStatus = SyncStatus.pending,
  });

  factory ContentPlannerItem.fromApi(Map<String, dynamic> json) {
    DateTime parseDate(dynamic value, DateTime fallback) {
      if (value == null) return fallback;
      final parsed = DateTime.tryParse(value.toString());
      return parsed?.toLocal() ?? fallback;
    }

    DateTime? parseOptionalDate(dynamic value) {
      if (value == null) return null;
      final parsed = DateTime.tryParse(value.toString());
      return parsed?.toLocal();
    }

    return ContentPlannerItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      serverId: (json['id'] as num?)?.toInt(),
      loggedUserId: (json['logged_user_id'] as num?)?.toInt() ?? 0,
      projectId: (json['project_id'] as num?)?.toInt() ?? 0,
      projectName: json['project_name']?.toString(),
      ownerId: (json['owner_id'] as num?)?.toInt(),
      ownerName: json['owner_name']?.toString(),
      title: json['title']?.toString() ?? '',
      channel: json['channel']?.toString(),
      status: json['status']?.toString() ?? 'idea',
      plannedFor: parseDate(json['planned_for'], DateTime.now()),
      publishedAt: parseOptionalDate(json['published_at']),
      content: json['content']?.toString(),
      caption: json['caption']?.toString(),
      resultNote: json['result_note']?.toString(),
      contentLink: json['content_link']?.toString(),
      assetLink: json['asset_link']?.toString(),
      thumbnailPath: json['thumbnail_path']?.toString(),
      thumbnailUrl: json['thumbnail_url']?.toString(),
      createdAt: parseOptionalDate(json['created_at']),
      updatedAt: parseOptionalDate(json['updated_at']),
      lastSyncedAt: parseOptionalDate(json['last_synced_at']),
      isSynced: true,
      syncStatus: SyncStatus.synced,
    );
  }

  factory ContentPlannerItem.fromDatabase(Map<String, dynamic> db) {
    DateTime? parseOptionalDate(dynamic value) {
      if (value == null) return null;
      final parsed = DateTime.tryParse(value.toString());
      return parsed?.toLocal();
    }

    return ContentPlannerItem(
      id: (db['id'] as num?)?.toInt() ?? 0,
      serverId: (db['server_id'] as num?)?.toInt(),
      loggedUserId: (db['logged_user_id'] as num?)?.toInt() ?? 0,
      projectId: (db['project_id'] as num?)?.toInt() ?? 0,
      projectName: db['project_name']?.toString(),
      ownerId: (db['owner_id'] as num?)?.toInt(),
      ownerName: db['owner_name']?.toString(),
      title: db['title']?.toString() ?? '',
      channel: db['channel']?.toString(),
      status: db['status']?.toString() ?? 'idea',
      plannedFor: parseOptionalDate(db['planned_for']) ?? DateTime.now(),
      publishedAt: parseOptionalDate(db['published_at']),
      content: db['content']?.toString(),
      caption: db['caption']?.toString(),
      resultNote: db['result_note']?.toString(),
      contentLink: db['content_link']?.toString(),
      assetLink: db['asset_link']?.toString(),
      thumbnailPath: db['thumbnail_path']?.toString(),
      thumbnailUrl: db['thumbnail_url']?.toString(),
      createdAt: parseOptionalDate(db['created_at']),
      updatedAt: parseOptionalDate(db['updated_at']),
      lastSyncedAt: parseOptionalDate(db['last_synced_at']),
      isSynced: db['is_synced'] == 1 || db['is_synced'] == '1',
      syncStatus:
          stringToSyncStatus((db['sync_status'] ?? 'pending').toString()),
    );
  }

  Map<String, dynamic> toDatabase() {
    return {
      if (id != 0) 'id': id,
      'server_id': serverId,
      'logged_user_id': loggedUserId,
      'project_id': projectId,
      'project_name': projectName,
      'owner_id': ownerId,
      'owner_name': ownerName,
      'title': title,
      'channel': channel,
      'status': status,
      'planned_for': plannedFor.toIso8601String(),
      'published_at': publishedAt?.toIso8601String(),
      'content': content,
      'caption': caption,
      'result_note': resultNote,
      'content_link': contentLink,
      'asset_link': assetLink,
      'thumbnail_path': thumbnailPath,
      'thumbnail_url': thumbnailUrl,
      'created_at':
          createdAt?.toIso8601String() ?? DateTime.now().toIso8601String(),
      'updated_at':
          updatedAt?.toIso8601String() ?? DateTime.now().toIso8601String(),
      'last_synced_at': lastSyncedAt?.toIso8601String(),
      'is_synced': isSynced ? 1 : 0,
      'sync_status': syncStatusToString(syncStatus),
    };
  }

  ContentPlannerItem copyWith({
    int? id,
    int? serverId,
    int? loggedUserId,
    int? projectId,
    String? projectName,
    int? ownerId,
    String? ownerName,
    String? title,
    String? channel,
    String? status,
    DateTime? plannedFor,
    DateTime? publishedAt,
    String? content,
    String? caption,
    String? resultNote,
    String? contentLink,
    String? assetLink,
    String? thumbnailPath,
    String? thumbnailUrl,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastSyncedAt,
    bool? isSynced,
    SyncStatus? syncStatus,
  }) {
    return ContentPlannerItem(
      id: id ?? this.id,
      serverId: serverId ?? this.serverId,
      loggedUserId: loggedUserId ?? this.loggedUserId,
      projectId: projectId ?? this.projectId,
      projectName: projectName ?? this.projectName,
      ownerId: ownerId ?? this.ownerId,
      ownerName: ownerName ?? this.ownerName,
      title: title ?? this.title,
      channel: channel ?? this.channel,
      status: status ?? this.status,
      plannedFor: plannedFor ?? this.plannedFor,
      publishedAt: publishedAt ?? this.publishedAt,
      content: content ?? this.content,
      caption: caption ?? this.caption,
      resultNote: resultNote ?? this.resultNote,
      contentLink: contentLink ?? this.contentLink,
      assetLink: assetLink ?? this.assetLink,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      isSynced: isSynced ?? this.isSynced,
      syncStatus: syncStatus ?? this.syncStatus,
    );
  }
}
