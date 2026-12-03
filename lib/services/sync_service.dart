import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart'; // âœ… Add for current user
import '../services/storage_service.dart'; // âœ… Add for user info
import '../services/database_helper.dart';
import '../repositories/project_repository.dart';
import '../repositories/ticket_repository.dart';
import '../repositories/comment_repository.dart';
import '../models/project_model.dart';
import '../models/ticket_model.dart';
import '../models/content_planner_item.dart';

class _SyncAuthException implements Exception {
  final String message;
  _SyncAuthException(this.message);

  @override
  String toString() => message;
}

class SyncService {
  static final SyncService instance = SyncService._internal();
  factory SyncService() => instance;
  SyncService._internal();

  final ApiService _apiService = ApiService();
  final AuthService _authService = AuthService(); // âœ… Add for current user
  final StorageService _storageService =
      StorageService(); // âœ… Add for user info
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;
  final ProjectRepository _projectRepo = ProjectRepository();
  final TicketRepository _ticketRepo = TicketRepository();
  final CommentRepository _commentRepo = CommentRepository();

  final _syncStatusController = StreamController<SyncStatus>.broadcast();
  Stream<SyncStatus> get syncStatusStream => _syncStatusController.stream;

  Timer? _autoSyncTimer;
  bool _isSyncing = false;
  bool _syncRequestedWhileRunning = false;
  final Map<int, DateTime> _ticketFetchBackoffUntil = {};
  bool _lastSyncAuthError = false;
  String? _lastSyncErrorMessage;

  bool get lastSyncAuthError => _lastSyncAuthError;
  String? get lastSyncErrorMessage => _lastSyncErrorMessage;

  _SyncAuthException? _toAuthSyncException(Object error) {
    if (error is _SyncAuthException) return error;
    if (error is ApiException &&
        (error.statusCode == 401 || error.statusCode == 403)) {
      return _SyncAuthException(
        'Sesi login berakhir atau tidak valid. Silakan login ulang.',
      );
    }
    return null;
  }

  void _scheduleQuickRetry({Duration delay = const Duration(seconds: 10)}) {
    unawaited(Future.delayed(delay, () async {
      if (_isSyncing) return;
      if (await isOnline(requireServer: true)) {
        await syncAll(force: true);
      }
    }));
  }

  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }

  Future<Ticket?> _resolveTicketByAnyId(int anyTicketId, int userId) async {
    final byLocal = await _ticketRepo.getTicketById(anyTicketId, userId);
    final byServer = await _ticketRepo.getTicketByServerId(anyTicketId, userId);

    if (byLocal != null && byServer != null && byLocal.id != byServer.id) {
      // Numeric collision: local id can equal another row's server_id.
      if (byLocal.serverId == null) {
        debugPrint(
          'WARN Ambiguous ticket id=$anyTicketId, using local ticket ${byLocal.id} (server_id is null)',
        );
        return byLocal;
      }
      debugPrint(
        'WARN Ambiguous ticket id=$anyTicketId, using server-matched ticket ${byServer.id}',
      );
      return byServer;
    }

    return byLocal ?? byServer;
  }

  Future<Project?> _resolveProjectByAnyId(int anyProjectId, int userId) async {
    final byLocal = await _projectRepo.getProjectById(anyProjectId, userId);
    final byServer =
        await _projectRepo.getProjectByServerId(anyProjectId, userId);

    if (byLocal != null && byServer != null && byLocal.id != byServer.id) {
      // Numeric collision: local id can equal another row's server_id.
      if (byLocal.serverId == null) {
        debugPrint(
          'WARN Ambiguous project id=$anyProjectId, using local project ${byLocal.id} (server_id is null)',
        );
        return byLocal;
      }
      debugPrint(
        'WARN Ambiguous project id=$anyProjectId, using server-matched project ${byServer.id}',
      );
      return byServer;
    }

    return byLocal ?? byServer;
  }

  Map<String, dynamic> _normalizeProjectJson(Map<String, dynamic> raw) {
    final nested = raw['project'];
    if (nested is Map) {
      final merged = Map<String, dynamic>.from(nested);
      raw.forEach((k, v) {
        if (!merged.containsKey(k)) merged[k] = v;
      });
      return merged;
    }
    return raw;
  }

  Map<String, dynamic> _normalizeTicketJson(Map<String, dynamic> raw) {
    final nested = raw['ticket'];
    if (nested is Map) {
      final merged = Map<String, dynamic>.from(nested);
      raw.forEach((k, v) {
        if (!merged.containsKey(k)) merged[k] = v;
      });
      return merged;
    }
    return raw;
  }

  String _norm(dynamic v) => (v ?? '').toString().trim().toLowerCase();

  String _remotePrefix(Map<String, dynamic> remote) =>
      _norm(remote['ticket_prefix'] ?? remote['prefix']);

  bool _matchesProjectSignature(Project local, Map<String, dynamic> remote) {
    final localName = _norm(local.name);
    final localPrefix = _norm(local.ticketPrefix);
    final remoteName = _norm(remote['name']);
    final remotePrefix = _remotePrefix(remote);

    if (remoteName.isEmpty || localName.isEmpty) return false;

    // Strong match: name + prefix (or no prefix on local).
    if (remoteName == localName &&
        (localPrefix.isEmpty || localPrefix == remotePrefix)) {
      return true;
    }

    // Fuzzy fallback: same name + same owner.
    final remoteOwnerId = _asInt(remote['owner_id']);
    if (remoteName == localName &&
        remoteOwnerId != null &&
        remoteOwnerId == local.ownerId) {
      return true;
    }

    return false;
  }

  Future<int?> _tryResolveServerProjectId(Project localProject) async {
    try {
      final serverProjects = await _apiService.getProjects();
      final sameName = serverProjects
          .where((p) => _norm(p['name']) == _norm(localProject.name))
          .toList();

      // Fast path: if server has exactly one project with same name.
      if (sameName.length == 1) {
        final id = _asInt(sameName.first['id']);
        if (id != null) return id;
      }

      for (final remote in serverProjects) {
        if (_matchesProjectSignature(localProject, remote)) {
          final id = _asInt(remote['id']);
          if (id != null) return id;
        }
      }
    } catch (e) {
      debugPrint(
        'âš ï¸ Failed resolving server project id for "${localProject.name}": $e',
      );
    }
    return null;
  }

  Future<void> initialize() async {
    debugPrint('ðŸ”„ SyncService initialized');

    Connectivity().onConnectivityChanged.listen((result) {
      if (result != ConnectivityResult.none) {
        debugPrint('ðŸ“¶ Network connected, triggering sync...');
        syncAll();
      }
    });
  }

  void startAutoSync({Duration interval = const Duration(minutes: 5)}) {
    _autoSyncTimer?.cancel();
    _autoSyncTimer = Timer.periodic(interval, (_) {
      if (!_isSyncing) syncAll();
    });
    debugPrint('ðŸ”„ Auto sync started (interval: ${interval.inMinutes}m)');
  }

  void stopAutoSync() {
    _autoSyncTimer?.cancel();
    debugPrint('â¸ï¸ Auto sync stopped');
  }

  Future<bool> isOnline({bool requireServer = false}) async {
    try {
      final result = await Connectivity().checkConnectivity();
      final hasNetwork = result != ConnectivityResult.none;
      if (!hasNetwork) return false;

      if (!requireServer) return true;

      final rawBase = _apiService.baseUrl.isNotEmpty
          ? _apiService.baseUrl
          : 'https://upm.padmoasm.com/api';
      final uri = Uri.parse(rawBase);

      try {
        final probeUri = Uri.parse(
          '${rawBase.replaceAll(RegExp(r"/+$"), "")}/login',
        );
        final probe = await http.get(
          probeUri,
          headers: const {
            'Accept': 'application/json',
            'User-Agent': 'UPM-Mobile/1.0',
          },
        ).timeout(const Duration(seconds: 4));
        if (probe.statusCode < 500) return true;
      } catch (_) {}

      try {
        final port =
            uri.hasPort ? uri.port : (uri.scheme == 'https' ? 443 : 80);
        final socket = await Socket.connect(
          uri.host,
          port,
          timeout: const Duration(seconds: 4),
        );
        socket.destroy();
        return true;
      } catch (_) {}

      // Keep optimistic behavior for offline-first queueing.
      return hasNetwork;
    } catch (e) {
      return false;
    }
  }

  Future<void> syncAll({bool force = false}) async {
    if (_isSyncing) {
      if (force) {
        _syncRequestedWhileRunning = true;
        debugPrint('SYNC already in progress, queued a follow-up sync');
      } else {
        debugPrint('Sync already in progress');
      }
      return;
    }

    if (!await isOnline(requireServer: true)) {
      debugPrint('Offline, skipping sync');
      return;
    }

    _isSyncing = true;
    _lastSyncAuthError = false;
    _lastSyncErrorMessage = null;
    _syncStatusController.add(SyncStatus.syncing);

    try {
      final userId = await _dbHelper.getCurrentUserId();
      if (userId == null) {
        debugPrint('No logged user, skipping sync');
        _syncStatusController.add(SyncStatus.synced);
        return;
      }

      debugPrint('Starting full sync for user $userId');

      final failedDeleteCount = await _syncPendingDeleteOperations(userId);
      final failedSyncCount =
          failedDeleteCount + await _syncPendingChanges(userId);
      final fetchOk = await _fetchLatestData(userId);
      final remaining = (await getSyncStats())['total'] ?? 0;

      if (failedSyncCount > 0 || !fetchOk) {
        _syncStatusController.add(SyncStatus.error);
        debugPrint(
          'Sync completed with issues: failed=$failedSyncCount, fetchOk=$fetchOk, remaining=$remaining',
        );
        _scheduleQuickRetry();
      } else if (remaining > 0) {
        _syncStatusController.add(SyncStatus.pending);
        debugPrint('Sync finished with pending items: $remaining');
        _scheduleQuickRetry();
      } else {
        _syncStatusController.add(SyncStatus.synced);
        debugPrint('Sync completed successfully');
      }
    } on _SyncAuthException catch (e) {
      _lastSyncAuthError = true;
      _lastSyncErrorMessage = e.message;
      _syncStatusController.add(SyncStatus.error);
      debugPrint('Sync auth failed: $e');
    } catch (e) {
      _lastSyncAuthError = false;
      _lastSyncErrorMessage = e.toString();
      _syncStatusController.add(SyncStatus.error);
      debugPrint('Sync failed: $e');
    } finally {
      _isSyncing = false;
      if (_syncRequestedWhileRunning) {
        _syncRequestedWhileRunning = false;
        debugPrint('Running queued follow-up sync');
        unawaited(syncAll());
      }
    }
  }

  Future<int> _syncPendingChanges(int userId) async {
    debugPrint('ðŸ“¤ Syncing pending changes...');

    var failed = 0;
    failed += await _syncPendingProjects(userId);
    failed += await _syncPendingTickets(userId);
    failed += await _syncPendingComments(userId);
    failed += await _syncPendingContentPlannerItems(userId);
    return failed;
  }

  Future<int> _syncPendingDeleteOperations(int userId) async {
    final items = await _dbHelper.getPendingDeleteOperations(userId);
    if (items.isEmpty) return 0;

    var failed = 0;

    for (final item in items) {
      final queueId = item['id'] as int;
      final tableName = (item['table_name'] ?? '').toString();
      final serverId = _asInt(item['server_id']);

      if (serverId == null) {
        await _dbHelper.markQueueItemFailed(
          queueId,
          'Missing server_id for queued delete',
        );
        failed += 1;
        continue;
      }

      try {
        await _dbHelper.markQueueItemProcessing(queueId);

        if (tableName == 'projects') {
          await _apiService.deleteProject(serverId, cascade: true);
        } else if (tableName == 'tickets') {
          await _apiService.deleteTicket(serverId);
        } else if (tableName == 'content_items') {
          await _apiService.deleteContentPlannerItem(serverId);
        } else {
          await _dbHelper.completeQueueItem(queueId);
          continue;
        }

        await _dbHelper.completeQueueItem(queueId);
      } catch (e) {
        final authError = _toAuthSyncException(e);
        if (authError != null) {
          throw authError;
        }

        final isAlreadyDeleted =
            e is ApiException && (e.statusCode == 404 || e.statusCode == 410);
        if (isAlreadyDeleted) {
          await _dbHelper.completeQueueItem(queueId);
          continue;
        }

        await _dbHelper.markQueueItemFailed(queueId, e.toString());
        failed += 1;
      }
    }

    return failed;
  }

  Future<int> _syncPendingProjects(int userId) async {
    final pendingProjects = await _projectRepo.getProjectsNeedingSync(userId);
    var failed = 0;

    for (final project in pendingProjects) {
      try {
        if (project.serverId == null) {
          // Pre-check to avoid duplicate create if server already has this project.
          final preResolved = await _tryResolveServerProjectId(project);
          if (preResolved != null) {
            await _projectRepo.updateServerIdAfterSync(project.id, preResolved);
            debugPrint(
              'âœ… Project pre-resolved: ${project.name} -> serverId=$preResolved',
            );
            continue;
          }

          const maxCreateAttempts = 3;
          var synced = false;

          for (var attempt = 1; attempt <= maxCreateAttempts; attempt++) {
            try {
              final apiResponse = await _apiService.createProject(
                name: project.name,
                prefix: project.ticketPrefix,
                description: project.description,
                ownerId: project.ownerId,
                type: project.type,
                statusType: project.statusType,
                userIds: project.members?.map((m) => m.userServerId).toList(),
              );

              final serverId = _asInt(apiResponse['id']) ??
                  _asInt(
                    (apiResponse['data'] is Map)
                        ? (apiResponse['data'] as Map)['id']
                        : null,
                  ) ??
                  _asInt(
                    (apiResponse['project'] is Map)
                        ? (apiResponse['project'] as Map)['id']
                        : null,
                  );

              if (serverId == null) {
                throw Exception('Server response missing project id');
              }

              await _projectRepo.updateServerIdAfterSync(
                project.id,
                serverId,
              );
              debugPrint('âœ… Project synced: ${project.name}');
              synced = true;
              break;
            } catch (e) {
              if (await isOnline()) {
                final resolvedServerId =
                    await _tryResolveServerProjectId(project);
                if (resolvedServerId != null) {
                  await _projectRepo.updateServerIdAfterSync(
                      project.id, resolvedServerId);
                  debugPrint(
                    'âœ… Project reconciled after failure: ${project.name} -> serverId=$resolvedServerId',
                  );
                  synced = true;
                  break;
                }
              }

              debugPrint(
                'âš ï¸ Project create attempt $attempt/$maxCreateAttempts failed for ${project.name}: $e',
              );
              if (attempt < maxCreateAttempts) {
                await Future.delayed(Duration(seconds: attempt));
              }
            }
          }

          if (!synced) {
            throw Exception('Failed to sync project after retries');
          }
        } else {
          await _apiService.updateProject(
            projectId: project.serverId!,
            name: project.name,
            description: project.description,
            userIds: project.members?.map((m) => m.userServerId).toList(),
          );

          await _projectRepo.updateSyncStatus(project.id, SyncStatus.synced);
          debugPrint('âœ… Project updated: ${project.name}');
        }
      } catch (e) {
        final authError = _toAuthSyncException(e);
        if (authError != null) {
          throw authError;
        }

        await _projectRepo.updateSyncStatus(project.id, SyncStatus.error);
        failed += 1;
        debugPrint('âŒ Failed to sync project: ${project.name} - $e');
      }
    }
    return failed;
  }

  Future<int> _syncPendingTickets(int userId) async {
    final pendingTickets = await _ticketRepo.getTicketsNeedingSync(userId);
    var failed = 0;

    for (final ticket in pendingTickets) {
      try {
        var project =
            await _projectRepo.getProjectById(ticket.projectId, userId);
        project ??= await _projectRepo.getProjectByServerId(
          ticket.projectId,
          userId,
        );
        if (project?.serverId == null) {
          debugPrint(
              'âš ï¸ Ticket parent project not synced yet, skipping...');
          continue;
        }

        if (ticket.serverId == null) {
          final apiResponse = await _apiService.createTicket(
            projectId: project!.serverId!,
            name: ticket.name,
            content: ticket.content,
            priority: ticket.priorityName ?? 'Normal',
            type: ticket.typeName ?? 'Task',
            estimation: ticket.estimation,
            responsibleUserIds:
                ticket.responsibleUsers?.map((u) => u.userServerId).toList(),
          );

          final serverTicketId = _asInt(apiResponse['id']) ??
              _asInt(
                (apiResponse['data'] is Map)
                    ? (apiResponse['data'] as Map)['id']
                    : null,
              ) ??
              _asInt(
                (apiResponse['ticket'] is Map)
                    ? (apiResponse['ticket'] as Map)['id']
                    : null,
              );

          if (serverTicketId == null) {
            throw Exception(
              'Server response missing ticket id for "${ticket.name}"',
            );
          }

          await _ticketRepo.updateServerIdAfterSync(
            ticket.id,
            serverTicketId,
          );

          await _trySyncChecklistForNewTicket(
            serverTicketId: serverTicketId,
            content: ticket.content,
          );

          debugPrint('âœ… Ticket synced: ${ticket.name}');
        } else {
          await _apiService.updateTicket(
            ticketId: ticket.serverId!,
            name: ticket.name,
            content: ticket.content,
            status: ticket.statusName,
            estimation: ticket.estimation,
            responsibleUserIds:
                ticket.responsibleUsers?.map((u) => u.userServerId).toList(),
          );

          await _ticketRepo.updateSyncStatus(ticket.id, SyncStatus.synced);
          debugPrint('âœ… Ticket updated: ${ticket.name}');
        }
      } catch (e) {
        final authError = _toAuthSyncException(e);
        if (authError != null) {
          throw authError;
        }

        await _ticketRepo.updateSyncStatus(ticket.id, SyncStatus.error);
        failed += 1;
        debugPrint('âŒ Failed to sync ticket: ${ticket.name} - $e');
      }
    }
    return failed;
  }

  Map<String, dynamic> _parseChecklistFromContent(String content) {
    final lines = content.split(RegExp(r'\r\n|\n|\r'));
    final items = <Map<String, dynamic>>[];
    final notes = <String>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final match =
          RegExp(r'^\s*\[( |x|X)\]\s*(.*)$').firstMatch(line.trimRight());
      if (match != null) {
        final text = (match.group(2) ?? '').trim();
        if (text.isEmpty) continue;
        items.add({
          'checked': (match.group(1) ?? ' ').toLowerCase() == 'x',
          'text': text,
        });
      } else if (line.trim().isNotEmpty) {
        notes.add(line.trim());
      }
    }

    return {'items': items, 'notes': notes};
  }

  Future<void> _trySyncChecklistForNewTicket({
    required int serverTicketId,
    String? content,
  }) async {
    if (content == null || content.trim().isEmpty) return;

    try {
      final parsed = _parseChecklistFromContent(content);
      final items =
          List<Map<String, dynamic>>.from(parsed['items'] as List? ?? const []);
      final notes =
          List<String>.from(parsed['notes'] as List? ?? const <String>[]);

      if (items.isEmpty) return;

      await _apiService.replaceTicketChecklist(
        ticketId: serverTicketId,
        items: items,
        notes: notes,
      );
    } catch (e) {
      // Ticket sync should not fail just because checklist sync failed.
      debugPrint(
        'âš ï¸ Failed to sync checklist for ticket serverId=$serverTicketId: $e',
      );
    }
  }

  Future<int> _syncPendingComments(int userId) async {
    final pendingComments = await _commentRepo.getCommentsNeedingSync(userId);
    var failed = 0;

    for (final comment in pendingComments) {
      try {
        var ticket = await _ticketRepo.getTicketById(comment.ticketId, userId);
        ticket ??= await _ticketRepo.getTicketByServerId(
          comment.ticketId,
          userId,
        );
        if (ticket?.serverId == null) {
          debugPrint(
              'âš ï¸ Comment parent ticket not synced yet, skipping...');
          continue;
        }

        if (comment.serverId == null) {
          Map<String, dynamic> apiResponse;

          if (comment.hasLocalImage) {
            apiResponse = await _apiService.createCommentWithImage(
              ticketId: ticket!.serverId!,
              content: comment.content,
              imagePath: comment.localImagePath!,
            );
          } else {
            apiResponse = await _apiService.createComment(
              ticketId: ticket!.serverId!,
              content: comment.content,
            );
          }

          final serverCommentId = _asInt(apiResponse['id']) ??
              _asInt(
                (apiResponse['data'] is Map)
                    ? (apiResponse['data'] as Map)['id']
                    : null,
              ) ??
              _asInt(
                (apiResponse['comment'] is Map)
                    ? (apiResponse['comment'] as Map)['id']
                    : null,
              );

          if (serverCommentId == null) {
            throw Exception('Server response missing comment id');
          }

          await _commentRepo.updateServerIdAfterSync(
            comment.id,
            serverCommentId,
          );

          if (apiResponse['image_path'] != null) {
            await _commentRepo.updateImagePathAfterUpload(
              comment.id,
              apiResponse['image_path'],
            );
          }

          debugPrint('âœ… Comment synced');
        }
      } catch (e) {
        final authError = _toAuthSyncException(e);
        if (authError != null) {
          throw authError;
        }

        await _commentRepo.updateSyncStatus(comment.id, SyncStatus.error);
        failed += 1;
        debugPrint('âŒ Failed to sync comment - $e');
      }
    }
    return failed;
  }

  Future<int> _syncPendingContentPlannerItems(int userId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'content_items',
      where: 'logged_user_id = ? AND sync_status IN (?, ?)',
      whereArgs: [userId, 'pending', 'error'],
      orderBy: 'updated_at ASC',
    );
    if (rows.isEmpty) return 0;

    var failed = 0;
    for (final row in rows) {
      final item = ContentPlannerItem.fromDatabase(row);
      try {
        final project =
            await _projectRepo.getProjectById(item.projectId, userId);
        if (project?.serverId == null) {
          debugPrint('Planner item  skipped: project not synced yet');
          continue;
        }

        if (item.serverId == null) {
          final created = await _apiService.createContentPlannerItem(
            projectId: project!.serverId!,
            ownerId: item.ownerId,
            title: item.title,
            channel: item.channel,
            status: item.status,
            plannedFor: item.plannedFor,
            content: item.content,
            contentLink: item.contentLink,
            assetLink: item.assetLink,
            caption: item.caption,
            resultNote: item.resultNote,
          );
          final serverId = _asInt(created['id']) ??
              _asInt((created['data'] is Map)
                  ? (created['data'] as Map)['id']
                  : null);
          if (serverId == null) {
            throw Exception('Server response missing content planner id');
          }
          await db.update(
            'content_items',
            {
              'server_id': serverId,
              'is_synced': 1,
              'sync_status': 'synced',
              'last_synced_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [item.id],
          );
        } else {
          await _apiService.updateContentPlannerItem(
            itemId: item.serverId!,
            projectId: project!.serverId,
            ownerId: item.ownerId,
            title: item.title,
            channel: item.channel,
            status: item.status,
            plannedFor: item.plannedFor,
            content: item.content,
            contentLink: item.contentLink,
            assetLink: item.assetLink,
            caption: item.caption,
            resultNote: item.resultNote,
          );
          await db.update(
            'content_items',
            {
              'is_synced': 1,
              'sync_status': 'synced',
              'last_synced_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [item.id],
          );
        }
      } catch (e) {
        final authError = _toAuthSyncException(e);
        if (authError != null) {
          throw authError;
        }
        failed += 1;
        await db.update(
          'content_items',
          {
            'is_synced': 0,
            'sync_status': 'error',
            'updated_at': DateTime.now().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [item.id],
        );
      }
    }
    return failed;
  }

  Future<bool> _fetchContentPlannerWindow(int userId) async {
    try {
      final focus = DateTime.now();
      final response = await _apiService.getContentPlannerItems(
        focusDate: focus,
        view: 'month',
      );
      final rows = (response['data'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      if (rows.isEmpty) return true;

      final db = await _dbHelper.database;
      for (final item in rows) {
        final serverProjectId = _asInt(item['project_id']);
        if (serverProjectId == null) continue;

        final project =
            await _projectRepo.getProjectByServerId(serverProjectId, userId);
        if (project == null) continue;

        final normalized = ContentPlannerItem.fromApi(item).copyWith(
          projectId: project.id,
          projectName: project.name,
          loggedUserId: userId,
          isSynced: true,
          syncStatus: SyncStatus.synced,
          lastSyncedAt: DateTime.now(),
        );
        await db.insert(
          'content_items',
          normalized.toDatabase(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      return true;
    } catch (e) {
      debugPrint('Failed to fetch content planner window: ');
      return false;
    }
  }

  Future<bool> _fetchLatestData(int userId) async {
    debugPrint('Fetching latest data from server...');
    final projectsOk = await _fetchProjects(userId);
    final plannerOk = await _fetchContentPlannerWindow(userId);
    return projectsOk && plannerOk;
  }

  Future<bool> _fetchProjects(int userId) async {
    try {
      final apiProjects = await _apiService.getProjects();
      final normalizedProjects =
          apiProjects.map(_normalizeProjectJson).toList(growable: false);

      final serverProjectIds = normalizedProjects
          .map((p) => _asInt(p['id']))
          .whereType<int>()
          .toSet();

      await _projectRepo.batchInsertFromApi(normalizedProjects, userId);

      for (final projectJson in normalizedProjects) {
        final serverProjectId = _asInt(projectJson['id']);
        if (serverProjectId == null) {
          debugPrint(
            'INFO Skip project with invalid server id: ${projectJson['id']}',
          );
          continue;
        }

        final localProject = await _projectRepo.getProjectByServerId(
          serverProjectId,
          userId,
        );

        if (localProject != null) {
          List<Map<String, dynamic>>? embeddedTickets;
          final rawTickets = projectJson['tickets'];
          if (rawTickets is List) {
            embeddedTickets = rawTickets
                .whereType<Map>()
                .map((e) => Map<String, dynamic>.from(e))
                .toList();
          }

          await _fetchTicketsForProject(
            localProject.id,
            serverProjectId,
            userId,
            embeddedTickets: embeddedTickets,
          );
        } else {
          debugPrint(
            'INFO Local project not found for server_id=$serverProjectId (user=$userId)',
          );
        }
      }

      await _projectRepo.pruneMissingServerProjects(userId, serverProjectIds);

      debugPrint('Projects fetched and cached');
      return true;
    } catch (e) {
      debugPrint('Failed to fetch projects: $e');
      return false;
    }
  }

  Future<void> _fetchTicketsForProject(
      int localProjectId, int serverProjectId, int userId,
      {List<Map<String, dynamic>>? embeddedTickets}) async {
    final backoffUntil = _ticketFetchBackoffUntil[serverProjectId];
    if (backoffUntil != null && DateTime.now().isBefore(backoffUntil)) {
      debugPrint(
        'Skip ticket fetch for project $serverProjectId due to backoff until $backoffUntil',
      );
      return;
    }

    try {
      var hasAuthoritativeTicketList = false;
      List<Map<String, dynamic>> apiTickets = [];
      try {
        apiTickets = await _apiService.getTickets(serverProjectId);
        hasAuthoritativeTicketList = true;
      } catch (e) {
        if (embeddedTickets != null) {
          debugPrint(
            'getTickets failed for project $serverProjectId, using embedded tickets (${embeddedTickets.length}): $e',
          );
          apiTickets = embeddedTickets;
        } else {
          rethrow;
        }
      }

      if (apiTickets.isEmpty &&
          embeddedTickets != null &&
          embeddedTickets.isNotEmpty) {
        debugPrint(
          'getTickets returned empty for project $serverProjectId, fallback to embedded tickets (${embeddedTickets.length})',
        );
        apiTickets = embeddedTickets;
        hasAuthoritativeTicketList = false;
      }

      apiTickets = apiTickets.map(_normalizeTicketJson).toList(growable: false);

      await _ticketRepo.batchInsertFromApi(apiTickets, userId, localProjectId);
      _ticketFetchBackoffUntil.remove(serverProjectId);

      if (hasAuthoritativeTicketList) {
        final serverTicketIds =
            apiTickets.map((t) => _asInt(t['id'])).whereType<int>().toSet();
        await _ticketRepo.pruneMissingServerTickets(
          userId,
          localProjectId,
          serverTicketIds,
        );
      }

      for (final ticketJson in apiTickets) {
        final ticketServerId = _asInt(ticketJson['id']);
        if (ticketServerId == null) continue;

        final localTicket = await _ticketRepo.getTicketByServerId(
          ticketServerId,
          userId,
        );

        if (localTicket == null) continue;

        final rawComments = ticketJson['comments'];
        if (rawComments is List) {
          final commentMaps = rawComments
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();

          await _commentRepo.batchInsertFromApi(
            commentMaps,
            userId,
            localTicket.id,
          );

          final serverCommentIds =
              commentMaps.map((c) => _asInt(c['id'])).whereType<int>().toSet();

          await _commentRepo.pruneMissingServerComments(
            userId,
            localTicket.id,
            serverCommentIds,
          );
        }
      }

      debugPrint(
        'Tickets fetched for project $serverProjectId (local=$localProjectId, count=${apiTickets.length})',
      );
    } catch (e) {
      debugPrint('Failed to fetch tickets: $e');
      final msg = e.toString().toLowerCase();
      if (msg.contains('timeout') || msg.contains('time out')) {
        final retryAt = DateTime.now().add(const Duration(minutes: 2));
        _ticketFetchBackoffUntil[serverProjectId] = retryAt;
        debugPrint(
          'Ticket fetch backoff set for project $serverProjectId until $retryAt',
        );
      }
    }
  }

  Future<void> _tryInstantSyncProject(
    Project project, {
    int attempt = 1,
  }) async {
    const maxAttempts = 6;

    final freshProject = await _projectRepo.getProjectById(
      project.id,
      project.loggedUserId,
    );
    if (freshProject == null) return;
    if (freshProject.serverId != null) return;

    // Avoid competing with an active full sync cycle, but keep retrying shortly.
    if (_isSyncing) {
      if (attempt <= maxAttempts) {
        final delayMs = 500 * attempt;
        debugPrint(
          'â­ï¸ Instant project sync deferred for "${freshProject.name}" (full sync in progress). Retry in ${delayMs}ms',
        );
        unawaited(
          Future.delayed(
            Duration(milliseconds: delayMs),
            () => _tryInstantSyncProject(freshProject, attempt: attempt + 1),
          ),
        );
      }
      return;
    }

    final online = await isOnline();
    if (!online) {
      debugPrint(
        'ðŸ“´ Project "${freshProject.name}" saved locally. Will sync when online.',
      );
      return;
    }

    _syncStatusController.add(SyncStatus.syncing);
    try {
      final apiResponse = await _apiService.createProject(
        name: freshProject.name,
        prefix: freshProject.ticketPrefix,
        description: freshProject.description,
        ownerId: freshProject.ownerId,
        type: freshProject.type,
        statusType: freshProject.statusType,
        userIds: freshProject.members?.map((m) => m.userServerId).toList(),
      );

      final serverId = _asInt(apiResponse['id']) ??
          _asInt(
            (apiResponse['data'] is Map)
                ? (apiResponse['data'] as Map)['id']
                : null,
          ) ??
          _asInt(
            (apiResponse['project'] is Map)
                ? (apiResponse['project'] as Map)['id']
                : null,
          );
      if (serverId == null) {
        throw Exception('Server response missing project id');
      }

      await _projectRepo.updateServerIdAfterSync(freshProject.id, serverId);
      _syncStatusController.add(SyncStatus.synced);
      debugPrint(
        'âš¡ Instant project sync success: "${freshProject.name}" local=${freshProject.id} -> server=$serverId',
      );
    } catch (e) {
      // Keep as pending/error so normal sync pipeline can retry safely.
      await _projectRepo.updateSyncStatus(freshProject.id, SyncStatus.error);
      _syncStatusController.add(SyncStatus.error);
      debugPrint(
          'âš ï¸ Instant project sync failed for "${freshProject.name}": $e');

      if (attempt <= maxAttempts) {
        unawaited(
          Future.delayed(
            Duration(seconds: attempt),
            () => _tryInstantSyncProject(freshProject, attempt: attempt + 1),
          ),
        );
      }

      // Quick retry path: try a forced full sync shortly after.
      unawaited(Future.delayed(const Duration(seconds: 3), () async {
        if (!_isSyncing && await isOnline()) {
          await syncAll(force: true);
        }
      }));
    }
  }

  Future<Project> createProject({
    required String name,
    required String ticketPrefix,
    String? description,
    required int ownerId,
    List<ProjectMember>? members,
  }) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final project = Project(
      id: 0,
      loggedUserId: userId,
      name: name,
      ticketPrefix: ticketPrefix,
      description: description,
      ownerId: ownerId,
      members: members,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      isSynced: false,
      syncStatus: SyncStatus.pending,
    );

    final savedProject = await _projectRepo.insertProject(project);
    debugPrint(
      'ðŸ“ Project created locally: "${savedProject.name}" (localId=${savedProject.id})',
    );
    unawaited(_tryInstantSyncProject(savedProject));

    return savedProject;
  }

  Future<Ticket> createTicket({
    required int projectId, // â† Could be server ID or local ID
    required String name,
    String? content,
    String? priority,
    String? type,
    DateTime? estimation,
    List<TicketResponsibleUser>? responsibleUsers,
  }) async {
    debugPrint('Creating ticket "$name" for project $projectId');

    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final project = await _resolveProjectByAnyId(projectId, userId);
    if (project == null) {
      throw Exception(
        'Project $projectId not found in local database. Please sync first.',
      );
    }
    final localProjectId = project.id;

    final ticket = Ticket(
      id: 0,
      serverId: null, // â† Add this
      loggedUserId: userId,
      projectId: localProjectId, // âœ… Use local ID!
      name: name,
      content: content,
      ownerId: userId,
      priorityId: 2,
      priorityName: priority ?? 'Normal',
      statusId: 1,
      statusName: 'To Do',
      typeId: 1,
      typeName: type ?? 'Task',
      estimation: estimation,
      responsibleUsers: responsibleUsers,
      comments: null, // â† Add this
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      lastSyncedAt: null, // â† Add this
      isSynced: false,
      syncStatus: SyncStatus.pending,
    );

    final savedTicket = await _ticketRepo.insertTicket(ticket);
    debugPrint('âœ… Ticket created with local ID: ${savedTicket.id}');

    if (await isOnline()) {
      syncAll(force: true);
    }

    return savedTicket;
  }

  Future<Comment> createComment({
    required int ticketId,
    required String content,
    String? localImagePath,
  }) async {
    debugPrint('ðŸ“ createComment called:');
    debugPrint('   ticketId parameter: $ticketId');
    debugPrint('   content: $content');

    // âœ… FIXED: Try AuthService first since it has runtime user data
    int? userId = _authService.currentUser?.id;
    debugPrint('   userId from AuthService: $userId');

    // Fallback to DB
    if (userId == null || userId == 0) {
      userId = await _dbHelper.getCurrentUserId();
      debugPrint('   âš ï¸ AuthService returned 0/null, using DB: $userId');
    }

    // Fallback to StorageService
    if (userId == null || userId == 0) {
      try {
        debugPrint('   ðŸ” Trying StorageService...');
        final userInfo = await _storageService.getUserInfo();
        debugPrint('   ðŸ“¦ StorageService returned: $userInfo');
        userId = userInfo?['id'];
        debugPrint(
            '   âš ï¸ DB returned 0/null, using StorageService: $userId');
      } catch (e) {
        debugPrint('   âŒ StorageService error: $e');
      }
    }

    // âœ… CRITICAL FIX: If still 0/null, show more helpful error
    if (userId == null || userId == 0) {
      throw Exception('User ID is 0 or null. This means:\n'
          '1. User data was not synced properly from server\n'
          '2. Please logout and login again\n'
          '3. Or trigger a full sync\n'
          'Current user: ${_authService.currentUser?.email ?? "unknown"}');
    }

    // Resolve ticketId to local ticket ID. Some legacy flows still pass server ID.
    final ticket = await _resolveTicketByAnyId(ticketId, userId);
    if (ticket == null) {
      throw Exception('Ticket tidak ditemukan di local database');
    }
    final localTicketId = ticket.id;

    // Get user name
    String userName = 'You';
    try {
      if (_authService.currentUser?.name != null) {
        userName = _authService.currentUser!.name;
        debugPrint('   ðŸ‘¤ Using name from AuthService: $userName');
      } else {
        final userInfo = await _storageService.getUserInfo();
        userName = userInfo?['name'] ?? 'You';
        debugPrint('   ðŸ‘¤ Using name from StorageService: $userName');
      }
    } catch (e) {
      debugPrint('   âš ï¸ Error getting userName: $e, using "You"');
    }

    final comment = Comment(
      id: 0,
      loggedUserId: userId,
      ticketId: localTicketId,
      authorServerId: userId,
      authorName: userName,
      content: content,
      localImagePath: localImagePath,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      isSynced: false,
      syncStatus: SyncStatus.pending,
    );

    debugPrint('   Comment object created:');
    debugPrint('      loggedUserId: ${comment.loggedUserId}');
    debugPrint('      ticketId(local): ${comment.ticketId}');
    debugPrint('      authorServerId: ${comment.authorServerId}');
    debugPrint('      authorName: ${comment.authorName}');

    final savedComment = await _commentRepo.insertComment(comment);

    debugPrint('âœ… Comment inserted with ID: ${savedComment.id}');

    if (await isOnline()) {
      syncAll(force: true);
    }

    return savedComment;
  }

  Future<void> deleteProject(int projectId, {bool cascade = false}) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final localProject = await _resolveProjectByAnyId(projectId, userId);
    if (localProject == null) {
      throw Exception('Project tidak ditemukan');
    }

    final localId = localProject.id;
    final serverId = localProject.serverId;
    final online = await isOnline();

    if (serverId != null) {
      if (online) {
        try {
          await _apiService.deleteProject(serverId, cascade: cascade);
          debugPrint(
            'OK Project deleted on server: local=$localId server=$serverId',
          );
        } catch (e) {
          await _dbHelper.enqueueDeleteOperation(
            userId: userId,
            tableName: 'projects',
            serverId: serverId,
            priority: 20,
          );
          debugPrint(
            'WARN Project delete queued after server failure: local=$localId server=$serverId error=$e',
          );
        }
      } else {
        await _dbHelper.enqueueDeleteOperation(
          userId: userId,
          tableName: 'projects',
          serverId: serverId,
          priority: 20,
        );
        debugPrint(
          'INFO Project delete queued (offline): local=$localId server=$serverId',
        );
      }
    } else {
      debugPrint(
        'INFO Project deleted locally only: local=$localId (no server_id)',
      );
    }

    await _projectRepo.deleteProject(localId);
  }

  Future<void> deleteTicket(int ticketId) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final localTicket = await _resolveTicketByAnyId(ticketId, userId);
    if (localTicket == null) {
      throw Exception('Ticket tidak ditemukan');
    }

    final localId = localTicket.id;
    final serverId = localTicket.serverId;
    final online = await isOnline();

    if (serverId != null) {
      if (online) {
        try {
          await _apiService.deleteTicket(serverId);
          debugPrint(
            'OK Ticket deleted on server: local=$localId server=$serverId',
          );
        } catch (e) {
          await _dbHelper.enqueueDeleteOperation(
            userId: userId,
            tableName: 'tickets',
            serverId: serverId,
            priority: 10,
          );
          debugPrint(
            'WARN Ticket delete queued after server failure: local=$localId server=$serverId error=$e',
          );
        }
      } else {
        await _dbHelper.enqueueDeleteOperation(
          userId: userId,
          tableName: 'tickets',
          serverId: serverId,
          priority: 10,
        );
        debugPrint(
          'INFO Ticket delete queued (offline): local=$localId server=$serverId',
        );
      }
    } else {
      debugPrint(
        'INFO Ticket deleted locally only: local=$localId (no server_id)',
      );
    }

    await _ticketRepo.deleteTicket(localId);
  }

  Future<void> updateTicket({
    required int ticketId,
    String? name,
    String? content,
    String? status,
    DateTime? estimation,
    List<int>? responsibleUserIds,
  }) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final ticket = await _resolveTicketByAnyId(ticketId, userId);
    if (ticket == null) throw Exception('Ticket not found');

    List<TicketResponsibleUser>? resolvedResponsibleUsers =
        ticket.responsibleUsers;
    if (responsibleUserIds != null) {
      resolvedResponsibleUsers = responsibleUserIds
          .map(
            (id) => TicketResponsibleUser(
              id: 0,
              ticketId: ticket.id,
              userServerId: id,
              createdAt: DateTime.now(),
            ),
          )
          .toList();
    }

    final updated = ticket.copyWith(
      name: name ?? ticket.name,
      content: content ?? ticket.content,
      statusName: status ?? ticket.statusName,
      estimation: estimation ?? ticket.estimation,
      responsibleUsers: resolvedResponsibleUsers,
      updatedAt: DateTime.now(),
      isSynced: false,
      syncStatus: SyncStatus.pending,
    );

    await _ticketRepo.updateTicket(updated);

    if (await isOnline()) {
      syncAll(force: true);
    }
  }

  Future<void> transferTicket({
    required int ticketId,
    required int targetProjectId,
  }) async {
    if (await isOnline()) {
      debugPrint('âš ï¸ Transfer ticket not fully implemented yet');
    } else {
      throw Exception('Transfer ticket requires internet connection');
    }
  }

  Future<void> updateTicketStatus(
    int ticketId,
    int statusId,
    String statusName,
  ) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final ticket = await _resolveTicketByAnyId(ticketId, userId);
    if (ticket == null) throw Exception('Ticket not found');

    await _ticketRepo.updateTicketStatus(ticket.id, statusId, statusName);

    if (await isOnline()) {
      syncAll(force: true);
    }
  }

  Future<List<Project>> getProjects() async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) return [];

    return await _projectRepo.getAllProjects(userId);
  }

  Future<List<Ticket>> getTicketsForProject(int projectId) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) return [];

    final project = await _resolveProjectByAnyId(projectId, userId);

    if (project == null) {
      debugPrint(
          'âš ï¸ getTicketsForProject: project not found for id=$projectId');
      return [];
    }

    final localProjectId = project.id;

    var tickets = await _ticketRepo.getTicketsByProject(localProjectId, userId);

    // Self-heal: if local cache empty but online, fetch this project's tickets directly.
    if (tickets.isEmpty && project.serverId != null && await isOnline()) {
      debugPrint(
        'â„¹ï¸ No local tickets for project local=$localProjectId server=${project.serverId}. Fetching from server...',
      );
      await _fetchTicketsForProject(
        localProjectId,
        project.serverId!,
        userId,
      );
      tickets = await _ticketRepo.getTicketsByProject(localProjectId, userId);
      debugPrint(
        'â„¹ï¸ After direct fetch: project $localProjectId has ${tickets.length} tickets',
      );
    }

    return tickets;
  }

  Future<List<Ticket>> getTickets(int projectId) async {
    return getTicketsForProject(projectId);
  }

  Future<List<Ticket>> getMyTickets() async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) return [];

    return await _ticketRepo.getMyTickets(userId);
  }

  Future<List<Comment>> getCommentsForTicket(int ticketId) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) return [];

    final ticket = await _resolveTicketByAnyId(ticketId, userId);
    if (ticket == null) return [];

    return await _commentRepo.getCommentsByTicket(ticket.id, userId);
  }

  Future<Project?> getProjectById(int projectId) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) return null;

    return await _resolveProjectByAnyId(projectId, userId);
  }

  Future<Ticket?> getTicketById(int ticketId) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) return null;

    return await _resolveTicketByAnyId(ticketId, userId);
  }

  Future<List<ContentPlannerItem>> getContentPlannerItems({
    DateTime? focusDate,
    String view = 'month',
    int? projectId,
  }) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) return [];

    final now = focusDate ?? DateTime.now();
    DateTime start;
    DateTime end;

    if (view == 'week') {
      final weekday = now.weekday;
      start = DateTime(now.year, now.month, now.day)
          .subtract(Duration(days: weekday - 1));
      end = start.add(const Duration(days: 6, hours: 23, minutes: 59));
    } else {
      final first = DateTime(now.year, now.month, 1);
      final last = DateTime(now.year, now.month + 1, 0);
      final offset = first.weekday - 1;
      start = first.subtract(Duration(days: offset));
      final rightPad = 7 - last.weekday;
      end = last.add(Duration(days: rightPad, hours: 23, minutes: 59));
    }

    final db = await _dbHelper.database;
    String where =
        'logged_user_id = ? AND planned_for >= ? AND planned_for <= ?';
    final args = <Object?>[
      userId,
      start.toIso8601String(),
      end.toIso8601String(),
    ];

    if (projectId != null) {
      where += ' AND project_id = ?';
      args.add(projectId);
    }

    var rows = await db.query(
      'content_items',
      where: where,
      whereArgs: args,
      orderBy: 'planned_for ASC',
    );

    if (await isOnline()) {
      try {
        int? serverProjectFilter;
        if (projectId != null) {
          final p = await _projectRepo.getProjectById(projectId, userId);
          serverProjectFilter = p?.serverId;
        }

        final response = await _apiService.getContentPlannerItems(
          focusDate: now,
          view: view,
          projectId: serverProjectFilter,
        );

        final apiRows = (response['data'] as List? ?? const [])
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();

        for (final item in apiRows) {
          final serverProjectId = _asInt(item['project_id']);
          if (serverProjectId == null) continue;
          final localProject =
              await _projectRepo.getProjectByServerId(serverProjectId, userId);
          if (localProject == null) continue;

          final normalized = ContentPlannerItem.fromApi(item).copyWith(
            projectId: localProject.id,
            projectName: localProject.name,
            loggedUserId: userId,
            isSynced: true,
            syncStatus: SyncStatus.synced,
            lastSyncedAt: DateTime.now(),
          );
          await db.insert(
            'content_items',
            normalized.toDatabase(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }

        rows = await db.query(
          'content_items',
          where: where,
          whereArgs: args,
          orderBy: 'planned_for ASC',
        );
      } catch (e) {
        debugPrint('Content planner fetch fallback to local cache: $e');
      }
    }

    return rows.map((e) => ContentPlannerItem.fromDatabase(e)).toList();
  }

  Future<ContentPlannerItem> createContentPlannerItem({
    required int projectId,
    required String title,
    required String status,
    required DateTime plannedFor,
    String? channel,
    String? content,
    String? caption,
    String? resultNote,
    String? contentLink,
    String? assetLink,
  }) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final project = await _projectRepo.getProjectById(projectId, userId);
    if (project == null) throw Exception('Project not found');

    final db = await _dbHelper.database;
    final now = DateTime.now();
    final item = ContentPlannerItem(
      id: 0,
      serverId: null,
      loggedUserId: userId,
      projectId: projectId,
      projectName: project.name,
      ownerId: userId,
      ownerName: _authService.currentUser?.name,
      title: title,
      channel: channel,
      status: status,
      plannedFor: plannedFor,
      content: content,
      caption: caption,
      resultNote: resultNote,
      contentLink: contentLink,
      assetLink: assetLink,
      createdAt: now,
      updatedAt: now,
      isSynced: false,
      syncStatus: SyncStatus.pending,
    );
    final localId = await db.insert('content_items', item.toDatabase());
    final created = item.copyWith(id: localId);

    if (await isOnline()) {
      unawaited(syncAll(force: true));
    }
    return created;
  }

  Future<void> updateContentPlannerItem(ContentPlannerItem item) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final db = await _dbHelper.database;
    final resolved = await _resolveContentItemByAnyId(item.id, userId);
    if (resolved == null) throw Exception('Content item not found');

    final updated = resolved.copyWith(
      projectId: item.projectId,
      projectName: item.projectName,
      title: item.title,
      channel: item.channel,
      status: item.status,
      plannedFor: item.plannedFor,
      content: item.content,
      caption: item.caption,
      resultNote: item.resultNote,
      contentLink: item.contentLink,
      assetLink: item.assetLink,
      updatedAt: DateTime.now(),
      isSynced: false,
      syncStatus: SyncStatus.pending,
    );

    await db.update(
      'content_items',
      updated.toDatabase(),
      where: 'id = ?',
      whereArgs: [resolved.id],
    );

    if (await isOnline()) {
      unawaited(syncAll(force: true));
    }
  }

  Future<void> deleteContentPlannerItem(int itemId) async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) throw Exception('No logged user');

    final db = await _dbHelper.database;
    final item = await _resolveContentItemByAnyId(itemId, userId);
    if (item == null) return;

    final online = await isOnline();
    if (item.serverId != null && online) {
      try {
        await _apiService.deleteContentPlannerItem(item.serverId!);
      } catch (_) {
        await _dbHelper.enqueueDeleteOperation(
          userId: userId,
          tableName: 'content_items',
          serverId: item.serverId!,
          priority: 8,
        );
      }
    } else if (item.serverId != null) {
      await _dbHelper.enqueueDeleteOperation(
        userId: userId,
        tableName: 'content_items',
        serverId: item.serverId!,
        priority: 8,
      );
    }

    await db.delete('content_items', where: 'id = ?', whereArgs: [item.id]);
  }

  Future<ContentPlannerItem?> _resolveContentItemByAnyId(
    int anyId,
    int userId,
  ) async {
    final db = await _dbHelper.database;
    final byLocal = await db.query(
      'content_items',
      where: 'id = ? AND logged_user_id = ?',
      whereArgs: [anyId, userId],
      limit: 1,
    );
    if (byLocal.isNotEmpty) {
      return ContentPlannerItem.fromDatabase(byLocal.first);
    }

    final byServer = await db.query(
      'content_items',
      where: 'server_id = ? AND logged_user_id = ?',
      whereArgs: [anyId, userId],
      limit: 1,
    );
    if (byServer.isNotEmpty) {
      return ContentPlannerItem.fromDatabase(byServer.first);
    }
    return null;
  }

  Future<Map<String, int>> getSyncStats() async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId == null) {
      return {
        'pending_projects': 0,
        'pending_tickets': 0,
        'pending_comments': 0,
        'total': 0,
      };
    }

    final pendingProjects = await _projectRepo.getUnsyncedProjectCount(userId);
    final pendingTickets = await _ticketRepo.getUnsyncedTicketCount(userId);
    final pendingComments = await _commentRepo.getUnsyncedCommentCount(userId);
    final db = await _dbHelper.database;
    final pendingContentRows = await db.rawQuery(
      'SELECT COUNT(*) as count FROM content_items WHERE logged_user_id = ? AND is_synced = 0',
      [userId],
    );
    final pendingContent = (pendingContentRows.first['count'] as int?) ?? 0;

    final pendingDeletes = await _dbHelper.getPendingDeleteQueueCount(userId);

    return {
      'pending_projects': pendingProjects,
      'pending_tickets': pendingTickets,
      'pending_comments': pendingComments,
      'pending_content_items': pendingContent,
      'pending_deletes': pendingDeletes,
      'total': pendingProjects +
          pendingTickets +
          pendingComments +
          pendingContent +
          pendingDeletes,
    };
  }

  Future<void> clearAllData() async {
    final userId = await _dbHelper.getCurrentUserId();
    if (userId != null) {
      await _dbHelper.clearUserData(userId);
      debugPrint('ðŸ—‘ï¸ All user data cleared');
    }
  }

  void dispose() {
    _autoSyncTimer?.cancel();
    _syncStatusController.close();
  }
}
