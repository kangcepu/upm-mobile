import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import '../models/ticket_model.dart';
import '../services/database_helper.dart';
import '../models/project_model.dart' show SyncStatus, syncStatusToString;

class CommentRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  Future<List<Comment>> getCommentsByTicket(
    int ticketId,
    int loggedUserId,
  ) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'comments',
      where: 'ticket_id = ? AND logged_user_id = ?',
      whereArgs: [ticketId, loggedUserId],
      orderBy: 'created_at ASC',
    );

    debugPrint('💬 Loaded ${result.length} comments for ticket $ticketId');

    return result.map((map) => Comment.fromDatabase(map)).toList();
  }

  Future<Comment?> getCommentById(int id, int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'comments',
      where: 'id = ? AND logged_user_id = ?',
      whereArgs: [id, loggedUserId],
      limit: 1,
    );

    if (result.isEmpty) return null;
    return Comment.fromDatabase(result.first);
  }

  Future<Comment?> getCommentByServerId(int serverId, int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'comments',
      where: 'server_id = ? AND logged_user_id = ?',
      whereArgs: [serverId, loggedUserId],
      limit: 1,
    );

    if (result.isEmpty) return null;
    return Comment.fromDatabase(result.first);
  }

  Future<List<Comment>> getCommentsNeedingSync(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'comments',
      where: 'logged_user_id = ? AND sync_status IN (?, ?)',
      whereArgs: [loggedUserId, 'pending', 'error'],
      orderBy: 'created_at ASC',
    );

    debugPrint('🔄 Found ${result.length} comments needing sync');

    return result.map((map) => Comment.fromDatabase(map)).toList();
  }

  Future<Comment> insertComment(Comment comment) async {
    final db = await _dbHelper.database;

    final id = await db.insert(
      'comments',
      comment.toDatabase(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    debugPrint('✅ Comment inserted (id=$id)');

    return comment.copyWith(id: id);
  }

  Future<void> batchInsertFromApi(
    List<Map<String, dynamic>> apiComments,
    int loggedUserId,
    int localTicketId,
  ) async {
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      for (final json in apiComments) {
        final comment = Comment.fromApiJson(json, loggedUserId);
        final data = comment.copyWith(ticketId: localTicketId).toDatabase();
        final serverId = comment.serverId;

        if (serverId != null) {
          final existing = await txn.query(
            'comments',
            columns: ['id', 'sync_status', 'is_synced'],
            where: 'server_id = ? AND logged_user_id = ?',
            whereArgs: [serverId, loggedUserId],
            limit: 1,
          );

          if (existing.isNotEmpty) {
            final row = existing.first;
            final localId = row['id'] as int;
            final syncStatus = (row['sync_status'] ?? 'synced').toString();
            final isSynced = row['is_synced'] == 1 || row['is_synced'] == '1';
            final hasPendingLocalChanges =
                !isSynced || syncStatus == 'pending' || syncStatus == 'error';

            if (hasPendingLocalChanges) {
              debugPrint(
                'INFO Skip remote overwrite for comment localId=$localId serverId=$serverId (local has pending changes)',
              );
              continue;
            }
          }
        }

        await txn.insert(
          'comments',
          data,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    debugPrint('INFO Batch merged ${apiComments.length} comments from API');
  }

  Future<int> pruneMissingServerComments(
    int loggedUserId,
    int localTicketId,
    Set<int> serverCommentIds,
  ) async {
    final db = await _dbHelper.database;
    var deleted = 0;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'comments',
        columns: ['id', 'server_id', 'sync_status', 'is_synced'],
        where: 'logged_user_id = ? AND ticket_id = ? AND server_id IS NOT NULL',
        whereArgs: [loggedUserId, localTicketId],
      );

      for (final row in rows) {
        final serverId = row['server_id'] as int?;
        if (serverId == null || serverCommentIds.contains(serverId)) continue;

        final syncStatus = (row['sync_status'] ?? 'synced').toString();
        final isSynced = row['is_synced'] == 1 || row['is_synced'] == '1';
        final hasPendingLocalChanges =
            !isSynced || syncStatus == 'pending' || syncStatus == 'error';

        if (hasPendingLocalChanges) {
          final localId = row['id'];
          debugPrint(
            'INFO Skip pruning comment localId=$localId serverId=$serverId (local has pending changes)',
          );
          continue;
        }

        deleted += await txn.delete(
          'comments',
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    });

    if (deleted > 0) {
      debugPrint(
        'INFO Pruned $deleted stale comment(s) from local cache for ticket $localTicketId',
      );
    }

    return deleted;
  }

  Future<void> updateComment(Comment comment) async {
    final db = await _dbHelper.database;

    final count = await db.update(
      'comments',
      comment.toDatabase(),
      where: 'id = ?',
      whereArgs: [comment.id],
    );

    debugPrint('✅ Comment updated ($count rows)');
  }

  Future<void> updateServerIdAfterSync(int localId, int serverId) async {
    final db = await _dbHelper.database;

    await db.update(
      'comments',
      {
        'server_id': serverId,
        'is_synced': 1,
        'sync_status': 'synced',
        'last_synced_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('✅ Comment synced: localId=$localId -> serverId=$serverId');
  }

  Future<void> updateSyncStatus(
    int localId,
    SyncStatus status, {
    String? error,
  }) async {
    final db = await _dbHelper.database;

    final data = {
      'sync_status': syncStatusToString(status),
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (status == SyncStatus.synced) {
      data['is_synced'] = '1';
      data['last_synced_at'] = DateTime.now().toIso8601String();
    } else {
      data['is_synced'] = '0';
    }

    await db.update(
      'comments',
      data,
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('📡 Comment sync status updated: $localId -> $status');
  }

  Future<void> updateImagePathAfterUpload(
    int localId,
    String serverImagePath,
  ) async {
    final db = await _dbHelper.database;

    await db.update(
      'comments',
      {
        'image_path': serverImagePath,
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('✅ Comment image uploaded: $localId -> $serverImagePath');
  }

  Future<void> deleteComment(int localId) async {
    final db = await _dbHelper.database;

    await db.delete(
      'comments',
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('🗑️ Comment deleted: $localId');
  }

  Future<void> clearCommentsForTicket(int ticketId) async {
    final db = await _dbHelper.database;

    await db.delete(
      'comments',
      where: 'ticket_id = ?',
      whereArgs: [ticketId],
    );

    debugPrint('🗑️ Cleared all comments for ticket $ticketId');
  }

  Future<int> getCommentCountForTicket(int ticketId) async {
    final db = await _dbHelper.database;

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM comments WHERE ticket_id = ?',
      [ticketId],
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<int> getUnsyncedCommentCount(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM comments WHERE logged_user_id = ? AND is_synced = 0',
      [loggedUserId],
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }
}
