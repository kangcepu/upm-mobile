// lib/repositories/user_repository.dart
import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import '../models/user_model.dart';
import '../services/database_helper.dart';

class UserRepository {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  // ==========================================
  // GET OPERATIONS
  // ==========================================

  /// Get all cached users
  Future<List<User>> getAllUsers() async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'users',
      orderBy: 'name ASC',
    );

    return result.map((map) => User.fromDatabase(map)).toList();
  }

  /// Get user by server ID
  Future<User?> getUserByServerId(int serverId) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'users',
      where: 'server_id = ?',
      whereArgs: [serverId],
      limit: 1,
    );

    if (result.isEmpty) return null;
    return User.fromDatabase(result.first);
  }

  /// Search users by name or email
  Future<List<User>> searchUsers(String query) async {
    final db = await _dbHelper.database;

    final result = await db.query(
      'users',
      where: 'name LIKE ? OR email LIKE ?',
      whereArgs: ['%$query%', '%$query%'],
      orderBy: 'name ASC',
      limit: 20,
    );

    return result.map((map) => User.fromDatabase(map)).toList();
  }

  // ==========================================
  // INSERT/UPDATE OPERATIONS
  // ==========================================

  /// Insert or update user (from API)
  Future<void> upsertUser(User user) async {
    final db = await _dbHelper.database;

    await db.insert(
      'users',
      user.toDatabase(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );

    debugPrint('✅ User cached: ${user.name}');
  }

  /// Batch insert users from API
  Future<void> batchInsertFromApi(List<Map<String, dynamic>> apiUsers) async {
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      for (final json in apiUsers) {
        final user = User.fromApiJson(json);
        await txn.insert(
          'users',
          user.toDatabase(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    debugPrint('✅ Batch cached ${apiUsers.length} users');
  }

  // ==========================================
  // DELETE OPERATIONS
  // ==========================================

  /// Clear all cached users
  Future<void> clearAllUsers() async {
    final db = await _dbHelper.database;

    await db.delete('users');

    debugPrint('🗑️ Cleared all cached users');
  }
}