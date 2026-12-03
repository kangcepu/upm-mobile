// lib/repositories/ticket_repository.dart
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import '../models/ticket_model.dart';
import '../services/database_helper.dart';
//import '../models/project_model.dart'; // Untuk SyncStatus
import '../models/project_model.dart' show SyncStatus, syncStatusToString;

class TicketRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  // ==========================================
  // GET OPERATIONS
  // ==========================================

  /// Get all tickets for a project
  Future<List<Ticket>> getTicketsByProject(
    int projectId,
    int loggedUserId,
  ) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'tickets',
      where: 'project_id = ? AND logged_user_id = ?',
      whereArgs: [projectId, loggedUserId],
      orderBy: 'updated_at DESC',
    );

    debugPrint('🎫 Loaded ${result.length} tickets for project $projectId');

    final tickets = <Ticket>[];
    for (final map in result) {
      final ticket = Ticket.fromDatabase(map);
      // Load responsible users
      final responsibleUsers = await _getResponsibleUsers(ticket.id);
      tickets.add(ticket.copyWith(responsibleUsers: responsibleUsers));
    }

    return tickets;
  }

  /// Get tickets where user is responsible
  Future<List<Ticket>> getMyTickets(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.rawQuery('''
      SELECT DISTINCT t.* 
      FROM tickets t
      INNER JOIN ticket_responsible_users tru ON t.id = tru.ticket_id
      WHERE tru.user_server_id = ? AND t.logged_user_id = ?
      ORDER BY t.updated_at DESC
    ''', [loggedUserId, loggedUserId]);

    debugPrint('👤 Loaded ${result.length} tickets for user $loggedUserId');

    final tickets = <Ticket>[];
    for (final map in result) {
      final ticket = Ticket.fromDatabase(map);
      final responsibleUsers = await _getResponsibleUsers(ticket.id);
      tickets.add(ticket.copyWith(responsibleUsers: responsibleUsers));
    }

    return tickets;
  }

  /// Get ticket by local ID
  Future<Ticket?> getTicketById(int id, int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'tickets',
      where: 'id = ? AND logged_user_id = ?',
      whereArgs: [id, loggedUserId],
      limit: 1,
    );

    if (result.isEmpty) return null;

    final ticket = Ticket.fromDatabase(result.first);
    final responsibleUsers = await _getResponsibleUsers(ticket.id);
    return ticket.copyWith(responsibleUsers: responsibleUsers);
  }

  /// Get ticket by server ID
  Future<Ticket?> getTicketByServerId(int serverId, int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'tickets',
      where: 'server_id = ? AND logged_user_id = ?',
      whereArgs: [serverId, loggedUserId],
      limit: 1,
    );

    if (result.isEmpty) return null;

    final ticket = Ticket.fromDatabase(result.first);
    final responsibleUsers = await _getResponsibleUsers(ticket.id);
    return ticket.copyWith(responsibleUsers: responsibleUsers);
  }

  /// Get tickets needing sync
  Future<List<Ticket>> getTicketsNeedingSync(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'tickets',
      where: 'logged_user_id = ? AND sync_status IN (?, ?)',
      whereArgs: [loggedUserId, 'pending', 'error'],
      orderBy: 'created_at ASC',
    );

    debugPrint('🔄 Found ${result.length} tickets needing sync');

    final tickets = <Ticket>[];
    for (final map in result) {
      final ticket = Ticket.fromDatabase(map);
      final responsibleUsers = await _getResponsibleUsers(ticket.id);
      tickets.add(ticket.copyWith(responsibleUsers: responsibleUsers));
    }

    return tickets;
  }

  // ==========================================
  // INSERT OPERATIONS
  // ==========================================

  /// Insert new ticket (offline creation)
  Future<Ticket> insertTicket(Ticket ticket) async {
    final db = await _dbHelper.database;

    final id = await db.insert(
      'tickets',
      ticket.toDatabase(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    debugPrint('✅ Ticket inserted: ${ticket.name} (id=$id)');

    // Insert responsible users if any
    if (ticket.responsibleUsers != null &&
        ticket.responsibleUsers!.isNotEmpty) {
      await _insertResponsibleUsers(id, ticket.responsibleUsers!);
    }

    return ticket.copyWith(id: id);
  }

  /// Batch insert tickets from API
  Future<void> batchInsertFromApi(
    List<Map<String, dynamic>> apiTickets,
    int loggedUserId,
    int localProjectId,
  ) async {
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      for (final json in apiTickets) {
        final ticket = Ticket.fromApiJson(json, loggedUserId, localProjectId)
            .copyWith(projectId: localProjectId);
        final serverId = ticket.serverId;
        final data = ticket.toDatabase();
        final writeData = Map<String, dynamic>.from(data)..remove('id');

        if (serverId == null) {
          debugPrint('INFO Skip ticket without server_id: ${ticket.name}');
          continue;
        }

        int localId;
        var shouldSyncResponsibleUsers = true;
        final existing = await txn.query(
          'tickets',
          columns: ['id', 'sync_status', 'is_synced'],
          where: 'server_id = ? AND logged_user_id = ?',
          whereArgs: [serverId, loggedUserId],
          limit: 1,
        );

        if (existing.isNotEmpty) {
          final row = existing.first;
          localId = row['id'] as int;
          final syncStatus = (row['sync_status'] ?? 'synced').toString();
          final isSynced = row['is_synced'] == 1 || row['is_synced'] == '1';
          final hasPendingLocalChanges =
              !isSynced || syncStatus == 'pending' || syncStatus == 'error';

          if (hasPendingLocalChanges) {
            shouldSyncResponsibleUsers = false;
            debugPrint(
              'INFO Skip remote overwrite for ticket localId=$localId serverId=$serverId (local has pending changes)',
            );
          } else {
            await txn.update(
              'tickets',
              writeData,
              where: 'id = ?',
              whereArgs: [localId],
            );
          }
        } else {
          localId = await txn.insert(
            'tickets',
            writeData,
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
        }

        if (shouldSyncResponsibleUsers) {
          await txn.delete(
            'ticket_responsible_users',
            where: 'ticket_id = ?',
            whereArgs: [localId],
          );

          if (ticket.responsibleUsers != null &&
              ticket.responsibleUsers!.isNotEmpty) {
            for (final user in ticket.responsibleUsers!) {
              await txn.insert(
                'ticket_responsible_users',
                user.copyWith(ticketId: localId).toDatabase(),
                conflictAlgorithm: ConflictAlgorithm.replace,
              );
            }
          }
        }
      }
    });

    debugPrint('INFO Batch merged ${apiTickets.length} tickets from API');
  }

  Future<int> pruneMissingServerTickets(
    int loggedUserId,
    int localProjectId,
    Set<int> serverTicketIds,
  ) async {
    final db = await _dbHelper.database;
    var deleted = 0;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'tickets',
        columns: ['id', 'server_id', 'sync_status', 'is_synced'],
        where:
            'logged_user_id = ? AND project_id = ? AND server_id IS NOT NULL',
        whereArgs: [loggedUserId, localProjectId],
      );

      for (final row in rows) {
        final serverId = row['server_id'] as int?;
        if (serverId == null || serverTicketIds.contains(serverId)) continue;

        final syncStatus = (row['sync_status'] ?? 'synced').toString();
        final isSynced = row['is_synced'] == 1 || row['is_synced'] == '1';
        final hasPendingLocalChanges =
            !isSynced || syncStatus == 'pending' || syncStatus == 'error';

        if (hasPendingLocalChanges) {
          final localId = row['id'];
          debugPrint(
            'INFO Skip pruning ticket localId=$localId serverId=$serverId (local has pending changes)',
          );
          continue;
        }

        deleted += await txn.delete(
          'tickets',
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    });

    if (deleted > 0) {
      debugPrint(
        'INFO Pruned $deleted stale ticket(s) from local cache for project $localProjectId',
      );
    }

    return deleted;
  }

  // ==========================================
  // UPDATE OPERATIONS
  // ==========================================

  /// Update ticket
  Future<void> updateTicket(Ticket ticket) async {
    final db = await _dbHelper.database;

    final count = await db.update(
      'tickets',
      ticket.toDatabase(),
      where: 'id = ?',
      whereArgs: [ticket.id],
    );

    debugPrint('✅ Ticket updated: ${ticket.name} ($count rows)');

    // Update responsible users if provided
    if (ticket.responsibleUsers != null) {
      await _updateResponsibleUsers(ticket.id, ticket.responsibleUsers!);
    }
  }

  /// Update server_id after sync
  Future<void> updateServerIdAfterSync(int localId, int serverId) async {
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      final localRows = await txn.query(
        'tickets',
        columns: ['id', 'logged_user_id', 'name', 'project_id'],
        where: 'id = ?',
        whereArgs: [localId],
        limit: 1,
      );

      if (localRows.isEmpty) {
        debugPrint(
          'WARN Ticket sync mapping skipped: local ticket $localId not found',
        );
        return;
      }

      final localRow = localRows.first;
      final loggedUserId = localRow['logged_user_id'] as int;
      final duplicateRows = await txn.query(
        'tickets',
        columns: ['id', 'name', 'project_id'],
        where: 'server_id = ? AND logged_user_id = ? AND id != ?',
        whereArgs: [serverId, loggedUserId, localId],
        limit: 1,
      );

      if (duplicateRows.isNotEmpty) {
        final duplicate = duplicateRows.first;
        final duplicateLocalId = duplicate['id'] as int;
        final localName =
            (localRow['name'] ?? '').toString().trim().toLowerCase();
        final duplicateName =
            (duplicate['name'] ?? '').toString().trim().toLowerCase();
        final sameProject = duplicate['project_id'] == localRow['project_id'];
        final likelySameTicket =
            sameProject && localName.isNotEmpty && localName == duplicateName;

        if (!likelySameTicket) {
          throw StateError(
            'Server ticket id $serverId already mapped to local ticket $duplicateLocalId',
          );
        }

        await txn.update(
          'comments',
          {'ticket_id': duplicateLocalId},
          where: 'ticket_id = ?',
          whereArgs: [localId],
        );

        await txn.delete(
          'tickets',
          where: 'id = ?',
          whereArgs: [localId],
        );

        final now = DateTime.now().toIso8601String();
        await txn.update(
          'tickets',
          {
            'is_synced': 1,
            'sync_status': 'synced',
            'last_synced_at': now,
            'updated_at': now,
          },
          where: 'id = ?',
          whereArgs: [duplicateLocalId],
        );

        debugPrint(
          'INFO Ticket sync reconciled duplicate: localId=$localId merged into localId=$duplicateLocalId (serverId=$serverId)',
        );
        return;
      }

      final now = DateTime.now().toIso8601String();
      await txn.update(
        'tickets',
        {
          'server_id': serverId,
          'is_synced': 1,
          'sync_status': 'synced',
          'last_synced_at': now,
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [localId],
      );
    });

    debugPrint('✅ Ticket synced: localId=$localId -> serverId=$serverId');
  }

  /// Update sync status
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
      'tickets',
      data,
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('📡 Ticket sync status updated: $localId -> $status');
  }

  /// Update ticket status (quick update)
  Future<void> updateTicketStatus(
    int localId,
    int statusId,
    String statusName,
  ) async {
    final db = await _dbHelper.database;

    await db.update(
      'tickets',
      {
        'status_id': statusId,
        'status_name': statusName,
        'is_synced': 0,
        'sync_status': 'pending',
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('✅ Ticket status updated: $localId -> $statusName');
  }

  // ==========================================
  // DELETE OPERATIONS
  // ==========================================

  /// Delete ticket
  Future<void> deleteTicket(int localId) async {
    final db = await _dbHelper.database;

    // CASCADE DELETE will handle responsible users and comments
    await db.delete(
      'tickets',
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('🗑️ Ticket deleted: $localId');
  }

  /// Clear all tickets for project
  Future<void> clearTicketsForProject(int projectId) async {
    final db = await _dbHelper.database;

    await db.delete(
      'tickets',
      where: 'project_id = ?',
      whereArgs: [projectId],
    );

    debugPrint('🗑️ Cleared all tickets for project $projectId');
  }

  // ==========================================
  // RESPONSIBLE USERS OPERATIONS
  // ==========================================

  /// Get responsible users for ticket
  Future<List<TicketResponsibleUser>> _getResponsibleUsers(int ticketId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'ticket_responsible_users',
      where: 'ticket_id = ?',
      whereArgs: [ticketId],
    );

    return result
        .map((map) => TicketResponsibleUser.fromDatabase(map))
        .toList();
  }

  /// Insert responsible users
  Future<void> _insertResponsibleUsers(
    int ticketId,
    List<TicketResponsibleUser> users,
  ) async {
    final db = await _dbHelper.database;

    for (final user in users) {
      await db.insert(
        'ticket_responsible_users',
        user.copyWith(ticketId: ticketId).toDatabase(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    debugPrint(
        '👥 Inserted ${users.length} responsible users for ticket $ticketId');
  }

  /// Update responsible users (replace all)
  Future<void> _updateResponsibleUsers(
    int ticketId,
    List<TicketResponsibleUser> users,
  ) async {
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      // Delete existing
      await txn.delete(
        'ticket_responsible_users',
        where: 'ticket_id = ?',
        whereArgs: [ticketId],
      );

      // Insert new
      for (final user in users) {
        await txn.insert(
          'ticket_responsible_users',
          user.copyWith(ticketId: ticketId).toDatabase(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    debugPrint(
        '👥 Updated ${users.length} responsible users for ticket $ticketId');
  }

  // ==========================================
  // STATISTICS
  // ==========================================

  /// Get ticket count for project
  Future<int> getTicketCountForProject(int projectId) async {
    final db = await _dbHelper.database;

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM tickets WHERE project_id = ?',
      [projectId],
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// Get unsynced ticket count
  Future<int> getUnsyncedTicketCount(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM tickets WHERE logged_user_id = ? AND is_synced = 0',
      [loggedUserId],
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }
}
