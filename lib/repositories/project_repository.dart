import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import '../models/project_model.dart';
import '../services/database_helper.dart';

class ProjectRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  Future<List<Project>> getAllProjects(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'projects',
      where: 'logged_user_id = ?',
      whereArgs: [loggedUserId],
      orderBy: 'updated_at DESC',
    );

    debugPrint('📦 Loaded ${result.length} projects for user $loggedUserId');

    return result.map((map) => Project.fromDatabase(map)).toList();
  }

  Future<Project?> getProjectById(int id, int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'projects',
      where: 'id = ? AND logged_user_id = ?',
      whereArgs: [id, loggedUserId],
      limit: 1,
    );

    if (result.isEmpty) return null;
    return Project.fromDatabase(result.first);
  }

  Future<Project?> getProjectByServerId(int serverId, int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'projects',
      where: 'server_id = ? AND logged_user_id = ?',
      whereArgs: [serverId, loggedUserId],
      limit: 1,
    );

    if (result.isEmpty) return null;
    return Project.fromDatabase(result.first);
  }

  Future<List<Project>> getProjectsNeedingSync(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'projects',
      where: 'logged_user_id = ? AND sync_status IN (?, ?)',
      whereArgs: [loggedUserId, 'pending', 'error'],
      orderBy: 'created_at ASC',
    );

    debugPrint('🔄 Found ${result.length} projects needing sync');

    return result.map((map) => Project.fromDatabase(map)).toList();
  }

  Future<Project> insertProject(Project project) async {
    final db = await _dbHelper.database;

    int id;
    if (project.serverId != null) {
      final existing = await db.query(
        'projects',
        columns: ['id'],
        where: 'server_id = ? AND logged_user_id = ?',
        whereArgs: [project.serverId, project.loggedUserId],
        limit: 1,
      );

      if (existing.isNotEmpty) {
        id = existing.first['id'] as int;
        final updateData = Map<String, dynamic>.from(project.toDatabase())
          ..remove('id');
        await db.update(
          'projects',
          updateData,
          where: 'id = ?',
          whereArgs: [id],
        );
      } else {
        id = await db.insert(
          'projects',
          project.toDatabase(),
          conflictAlgorithm: ConflictAlgorithm.abort,
        );
      }
    } else {
      id = await db.insert(
        'projects',
        project.toDatabase(),
        conflictAlgorithm: ConflictAlgorithm.abort,
      );
    }

    debugPrint('✅ Project inserted: ${project.name} (id=$id)');

    if (project.members != null && project.members!.isNotEmpty) {
      await db.delete(
        'project_members',
        where: 'project_id = ?',
        whereArgs: [id],
      );
      await _insertProjectMembers(id, project.members!);
    }

    return project.copyWith(id: id);
  }

  Future<void> batchInsertFromApi(
    List<Map<String, dynamic>> apiProjects,
    int loggedUserId,
  ) async {
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      for (final json in apiProjects) {
        final project = Project.fromApiJson(json, loggedUserId);
        final data = project.toDatabase();

        int localId;
        var shouldSyncMembers = true;
        final existing = await txn.query(
          'projects',
          columns: ['id', 'sync_status', 'is_synced'],
          where: 'server_id = ? AND logged_user_id = ?',
          whereArgs: [project.serverId, loggedUserId],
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
            shouldSyncMembers = false;
            debugPrint(
              'INFO Skip remote overwrite for project localId=$localId serverId=${project.serverId} (local has pending changes)',
            );
          } else {
            final updateData = Map<String, dynamic>.from(data)..remove('id');
            await txn.update(
              'projects',
              updateData,
              where: 'id = ?',
              whereArgs: [localId],
            );
          }
        } else {
          localId = await txn.insert(
            'projects',
            data,
            conflictAlgorithm: ConflictAlgorithm.abort,
          );
        }

        if (shouldSyncMembers &&
            project.members != null &&
            project.members!.isNotEmpty) {
          await txn.delete(
            'project_members',
            where: 'project_id = ?',
            whereArgs: [localId],
          );

          for (final member in project.members!) {
            await txn.insert(
              'project_members',
              member.copyWith(projectId: localId).toDatabase(),
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }
        }
      }
    });

    debugPrint('INFO Batch merged ${apiProjects.length} projects from API');
  }

  Future<int> pruneMissingServerProjects(
    int loggedUserId,
    Set<int> serverProjectIds,
  ) async {
    final db = await _dbHelper.database;
    var deleted = 0;

    await db.transaction((txn) async {
      final rows = await txn.query(
        'projects',
        columns: ['id', 'server_id', 'sync_status', 'is_synced'],
        where: 'logged_user_id = ? AND server_id IS NOT NULL',
        whereArgs: [loggedUserId],
      );

      for (final row in rows) {
        final serverId = row['server_id'] as int?;
        if (serverId == null || serverProjectIds.contains(serverId)) continue;

        final syncStatus = (row['sync_status'] ?? 'synced').toString();
        final isSynced = row['is_synced'] == 1 || row['is_synced'] == '1';
        final hasPendingLocalChanges =
            !isSynced || syncStatus == 'pending' || syncStatus == 'error';

        if (hasPendingLocalChanges) {
          final localId = row['id'];
          debugPrint(
            'INFO Skip pruning project localId=$localId serverId=$serverId (local has pending changes)',
          );
          continue;
        }

        deleted += await txn.delete(
          'projects',
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    });

    if (deleted > 0) {
      debugPrint('INFO Pruned $deleted stale project(s) from local cache');
    }

    return deleted;
  }

  Future<void> updateProject(Project project) async {
    final db = await _dbHelper.database;

    final count = await db.update(
      'projects',
      project.toDatabase(),
      where: 'id = ?',
      whereArgs: [project.id],
    );

    debugPrint('✅ Project updated: ${project.name} ($count rows)');

    if (project.members != null) {
      await _updateProjectMembers(project.id, project.members!);
    }
  }

  Future<void> updateServerIdAfterSync(int localId, int serverId) async {
    final db = await _dbHelper.database;

    await db.update(
      'projects',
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

    debugPrint('✅ Project synced: localId=$localId -> serverId=$serverId');
  }

  Future<void> updateSyncStatus(
    int localId,
    SyncStatus status, {
    bool? isSynced,
    String? error,
  }) async {
    final db = await _dbHelper.database;

    final data = {
      'sync_status': syncStatusToString(status),
      'updated_at': DateTime.now().toIso8601String(),
    };

    if (isSynced != null) {
      data['is_synced'] = isSynced ? '1' : '0';
      data['last_synced_at'] = DateTime.now().toIso8601String();
    } else {
      data['is_synced'] = '0';
    }

    await db.update(
      'projects',
      data,
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('📡 Project sync status updated: $localId -> $status');
  }

  Future<void> deleteProject(int localId) async {
    final db = await _dbHelper.database;

    await db.delete(
      'projects',
      where: 'id = ?',
      whereArgs: [localId],
    );

    debugPrint('🗑️ Project deleted: $localId');
  }

  Future<void> clearAllProjects(int loggedUserId) async {
    final db = await _dbHelper.database;

    await db.delete(
      'projects',
      where: 'logged_user_id = ?',
      whereArgs: [loggedUserId],
    );

    debugPrint('🗑️ Cleared all projects for user $loggedUserId');
  }

  Future<List<ProjectMember>> getProjectMembers(int projectId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'project_members',
      where: 'project_id = ?',
      whereArgs: [projectId],
    );

    return result.map((map) => ProjectMember.fromDatabase(map)).toList();
  }

  Future<void> _insertProjectMembers(
    int projectId,
    List<ProjectMember> members,
  ) async {
    final db = await _dbHelper.database;

    for (final member in members) {
      await db.insert(
        'project_members',
        member.copyWith(projectId: projectId).toDatabase(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    debugPrint('👥 Inserted ${members.length} members for project $projectId');
  }

  Future<void> _updateProjectMembers(
    int projectId,
    List<ProjectMember> members,
  ) async {
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      await txn.delete(
        'project_members',
        where: 'project_id = ?',
        whereArgs: [projectId],
      );

      for (final member in members) {
        await txn.insert(
          'project_members',
          member.copyWith(projectId: projectId).toDatabase(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    debugPrint('👥 Updated ${members.length} members for project $projectId');
  }

  Future<int> getProjectCount(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM projects WHERE logged_user_id = ?',
      [loggedUserId],
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<int> getUnsyncedProjectCount(int loggedUserId) async {
    final db = await _dbHelper.database;

    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM projects WHERE logged_user_id = ? AND is_synced = 0',
      [loggedUserId],
    );

    return Sqflite.firstIntValue(result) ?? 0;
  }
}
