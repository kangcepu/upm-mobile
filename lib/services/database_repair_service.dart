import 'package:flutter/foundation.dart';
import 'package:upm/services/database_helper.dart';

class DatabaseRepairService {
  static final DatabaseRepairService _instance =
      DatabaseRepairService._internal();
  factory DatabaseRepairService() => _instance;
  DatabaseRepairService._internal();

  final DatabaseHelper _db = DatabaseHelper.instance;

  /// Lightweight repair for local cache integrity.
  /// Returns true when at least one row was repaired/removed.
  Future<bool> repairDatabase(String token) async {
    debugPrint('DB repair started');
    var repairedRows = 0;

    try {
      final db = await _db.database;
      await db.transaction((txn) async {
        // Remove tickets that reference missing projects.
        repairedRows += await txn.rawDelete(
          '''
          DELETE FROM tickets
          WHERE project_id NOT IN (SELECT id FROM projects)
          ''',
        );

        // Remove comments that reference missing tickets.
        repairedRows += await txn.rawDelete(
          '''
          DELETE FROM comments
          WHERE ticket_id NOT IN (SELECT id FROM tickets)
          ''',
        );
      });

      debugPrint('DB repair completed. Repaired rows: $repairedRows');
      return repairedRows > 0;
    } catch (e) {
      debugPrint('DB repair failed: $e');
      return false;
    }
  }
}
