import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  // Database version untuk migration
  static const int _databaseVersion = 3; // Increment dari versi sebelumnya

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('upm_offline.db');
    return _database!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: _databaseVersion,
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
      onConfigure: _onConfigure,
    );
  }

  // Enable foreign keys
  Future<void> _onConfigure(Database db) async {
    await db.execute('PRAGMA foreign_keys = ON');
  }

  Future<void> _createDB(Database db, int version) async {
    // ==========================================
    // SYNC QUEUE TABLE (CRITICAL!)
    // ==========================================
    await db.execute('''
      CREATE TABLE sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        operation TEXT NOT NULL CHECK(operation IN ('CREATE', 'UPDATE', 'DELETE')),
        table_name TEXT NOT NULL,
        local_id INTEGER,
        server_id INTEGER,
        payload TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        retry_count INTEGER DEFAULT 0,
        max_retries INTEGER DEFAULT 3,
        status TEXT DEFAULT 'pending' CHECK(status IN ('pending', 'processing', 'success', 'failed')),
        error_message TEXT,
        priority INTEGER DEFAULT 0
      )
    ''');

    // ==========================================
    // USERS (Cached from API)
    // ==========================================
    await db.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER UNIQUE NOT NULL,
        name TEXT NOT NULL,
        email TEXT NOT NULL UNIQUE,
        role TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_synced_at TEXT
      )
    ''');

    // ==========================================
    // PROJECTS
    // ==========================================
    await db.execute('''
      CREATE TABLE projects (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        logged_user_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        ticket_prefix TEXT NOT NULL,
        description TEXT,
        owner_id INTEGER NOT NULL,
        status_id INTEGER DEFAULT 1,
        type TEXT DEFAULT 'Kanban',
        status_type TEXT DEFAULT 'Default',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_synced_at TEXT,
        is_synced INTEGER DEFAULT 0 CHECK(is_synced IN (0, 1)),
        sync_status TEXT DEFAULT 'synced' CHECK(sync_status IN ('synced', 'pending', 'syncing', 'conflict', 'error')),
        UNIQUE(server_id, logged_user_id) ON CONFLICT REPLACE
      )
    ''');

    // Project Members
    await db.execute('''
      CREATE TABLE project_members (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        project_id INTEGER NOT NULL,
        user_server_id INTEGER NOT NULL,
        role TEXT DEFAULT 'employee' CHECK(role IN ('employee', 'customer', 'administrator')),
        created_at TEXT NOT NULL,
        UNIQUE(project_id, user_server_id) ON CONFLICT REPLACE,
        FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
      )
    ''');

    // ==========================================
    // TICKETS
    // ==========================================
    await db.execute('''
      CREATE TABLE tickets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        logged_user_id INTEGER NOT NULL,
        project_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        content TEXT,
        owner_id INTEGER NOT NULL,
        priority_id INTEGER,
        priority_name TEXT,
        status_id INTEGER,
        status_name TEXT DEFAULT 'Todo',
        type_id INTEGER,
        type_name TEXT,
        estimation TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_synced_at TEXT,
        is_synced INTEGER DEFAULT 0 CHECK(is_synced IN (0, 1)),
        sync_status TEXT DEFAULT 'synced' CHECK(sync_status IN ('synced', 'pending', 'syncing', 'conflict', 'error')),
        UNIQUE(server_id, logged_user_id) ON CONFLICT REPLACE,
        FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
      )
    ''');

    // Ticket Responsible Users
    await db.execute('''
      CREATE TABLE ticket_responsible_users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        ticket_id INTEGER NOT NULL,
        user_server_id INTEGER NOT NULL,
        created_at TEXT NOT NULL,
        UNIQUE(ticket_id, user_server_id) ON CONFLICT REPLACE,
        FOREIGN KEY (ticket_id) REFERENCES tickets (id) ON DELETE CASCADE
      )
    ''');

    // ==========================================
    // COMMENTS
    // ==========================================
    await db.execute('''
      CREATE TABLE comments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        logged_user_id INTEGER NOT NULL,
        ticket_id INTEGER NOT NULL,
        content TEXT NOT NULL,
        image_path TEXT,
        local_image_path TEXT,
        author_server_id INTEGER NOT NULL,
        author_name TEXT,
        author_email TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_synced_at TEXT,
        is_synced INTEGER DEFAULT 0 CHECK(is_synced IN (0, 1)),
        sync_status TEXT DEFAULT 'synced' CHECK(sync_status IN ('synced', 'pending', 'syncing', 'conflict', 'error')),
        UNIQUE(server_id, logged_user_id) ON CONFLICT REPLACE,
        FOREIGN KEY (ticket_id) REFERENCES tickets (id) ON DELETE CASCADE
      )
    ''');

    // ==========================================
    // CONTENT PLANNER ITEMS
    // ==========================================
    await db.execute('''
      CREATE TABLE content_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER,
        logged_user_id INTEGER NOT NULL,
        project_id INTEGER NOT NULL,
        project_name TEXT,
        owner_id INTEGER,
        owner_name TEXT,
        title TEXT NOT NULL,
        channel TEXT,
        status TEXT NOT NULL,
        planned_for TEXT NOT NULL,
        published_at TEXT,
        content TEXT,
        caption TEXT,
        result_note TEXT,
        content_link TEXT,
        asset_link TEXT,
        thumbnail_path TEXT,
        thumbnail_url TEXT,
        meta TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        last_synced_at TEXT,
        is_synced INTEGER DEFAULT 0 CHECK(is_synced IN (0, 1)),
        sync_status TEXT DEFAULT 'synced' CHECK(sync_status IN ('synced', 'pending', 'syncing', 'conflict', 'error')),
        UNIQUE(server_id, logged_user_id) ON CONFLICT REPLACE,
        FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
      )
    ''');

    // ==========================================
    // LOOKUP TABLES (Cached, no user_id needed)
    // ==========================================
    await db.execute('''
      CREATE TABLE ticket_statuses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER UNIQUE NOT NULL,
        name TEXT NOT NULL UNIQUE,
        color TEXT,
        order_index INTEGER DEFAULT 0,
        last_synced_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE ticket_priorities (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER UNIQUE NOT NULL,
        name TEXT NOT NULL UNIQUE,
        color TEXT,
        order_index INTEGER DEFAULT 0,
        last_synced_at TEXT
      )
    ''');

    await db.execute('''
      CREATE TABLE ticket_types (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        server_id INTEGER UNIQUE NOT NULL,
        name TEXT NOT NULL UNIQUE,
        icon TEXT,
        last_synced_at TEXT
      )
    ''');

    // ==========================================
    // METADATA TABLE (Store app config)
    // ==========================================
    await db.execute('''
      CREATE TABLE app_metadata (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    // ==========================================
    // INDEXES untuk Performance
    // ==========================================
    await db.execute(
        'CREATE INDEX idx_projects_logged_user ON projects(logged_user_id)');
    await db.execute('CREATE INDEX idx_projects_synced ON projects(is_synced)');
    await db
        .execute('CREATE INDEX idx_projects_status ON projects(sync_status)');

    await db.execute('CREATE INDEX idx_tickets_project ON tickets(project_id)');
    await db.execute(
        'CREATE INDEX idx_tickets_logged_user ON tickets(logged_user_id)');
    await db.execute('CREATE INDEX idx_tickets_synced ON tickets(is_synced)');
    await db.execute('CREATE INDEX idx_tickets_owner ON tickets(owner_id)');

    await db.execute('CREATE INDEX idx_comments_ticket ON comments(ticket_id)');
    await db.execute(
        'CREATE INDEX idx_comments_logged_user ON comments(logged_user_id)');

    await db.execute(
        'CREATE INDEX idx_content_items_user ON content_items(logged_user_id)');
    await db.execute(
        'CREATE INDEX idx_content_items_project ON content_items(project_id)');
    await db.execute(
        'CREATE INDEX idx_content_items_planned ON content_items(planned_for)');
    await db.execute(
        'CREATE INDEX idx_content_items_synced ON content_items(is_synced)');

    await db
        .execute('CREATE INDEX idx_sync_queue_status ON sync_queue(status)');
    await db.execute('CREATE INDEX idx_sync_queue_user ON sync_queue(user_id)');
    await db.execute(
        'CREATE INDEX idx_sync_queue_priority ON sync_queue(priority DESC)');

    // Insert default lookup data
    await _insertDefaultLookupData(db);
  }

  Future<void> _insertDefaultLookupData(Database db) async {
    // Default statuses
    await db.insert('ticket_statuses', {
      'server_id': 1,
      'name': 'Todo',
      'color': '#808080',
      'order_index': 1,
      'last_synced_at': DateTime.now().toIso8601String(),
    });

    await db.insert('ticket_statuses', {
      'server_id': 2,
      'name': 'In Progress',
      'color': '#FFA500',
      'order_index': 2,
      'last_synced_at': DateTime.now().toIso8601String(),
    });

    await db.insert('ticket_statuses', {
      'server_id': 3,
      'name': 'Done',
      'color': '#00FF00',
      'order_index': 3,
      'last_synced_at': DateTime.now().toIso8601String(),
    });

    // Default priorities
    await db.insert('ticket_priorities', {
      'server_id': 1,
      'name': 'Low',
      'color': '#00FF00',
      'order_index': 1,
      'last_synced_at': DateTime.now().toIso8601String(),
    });

    await db.insert('ticket_priorities', {
      'server_id': 2,
      'name': 'Medium',
      'color': '#FFA500',
      'order_index': 2,
      'last_synced_at': DateTime.now().toIso8601String(),
    });

    await db.insert('ticket_priorities', {
      'server_id': 3,
      'name': 'High',
      'color': '#FF0000',
      'order_index': 3,
      'last_synced_at': DateTime.now().toIso8601String(),
    });
  }

  // ==========================================
  // MIGRATION HANDLER
  // ==========================================
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Migration dari version 1 ke 2
      // Add logged_user_id to existing tables
      try {
        await db
            .execute('ALTER TABLE projects ADD COLUMN logged_user_id INTEGER');
        await db
            .execute('ALTER TABLE tickets ADD COLUMN logged_user_id INTEGER');
        await db
            .execute('ALTER TABLE comments ADD COLUMN logged_user_id INTEGER');

        // Add sync_status column
        await db.execute(
            'ALTER TABLE projects ADD COLUMN sync_status TEXT DEFAULT "synced"');
        await db.execute(
            'ALTER TABLE tickets ADD COLUMN sync_status TEXT DEFAULT "synced"');
        await db.execute(
            'ALTER TABLE comments ADD COLUMN sync_status TEXT DEFAULT "synced"');
      } catch (e) {
        print('Migration error: $e');
        // If migration fails, recreate database
        await _recreateDatabase(db);
      }
    }

    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS content_items (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          server_id INTEGER,
          logged_user_id INTEGER NOT NULL,
          project_id INTEGER NOT NULL,
          project_name TEXT,
          owner_id INTEGER,
          owner_name TEXT,
          title TEXT NOT NULL,
          channel TEXT,
          status TEXT NOT NULL,
          planned_for TEXT NOT NULL,
          published_at TEXT,
          content TEXT,
          caption TEXT,
          result_note TEXT,
          content_link TEXT,
          asset_link TEXT,
          thumbnail_path TEXT,
          thumbnail_url TEXT,
          meta TEXT,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          last_synced_at TEXT,
          is_synced INTEGER DEFAULT 0 CHECK(is_synced IN (0, 1)),
          sync_status TEXT DEFAULT 'synced' CHECK(sync_status IN ('synced', 'pending', 'syncing', 'conflict', 'error')),
          UNIQUE(server_id, logged_user_id) ON CONFLICT REPLACE,
          FOREIGN KEY (project_id) REFERENCES projects (id) ON DELETE CASCADE
        )
      ''');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_content_items_user ON content_items(logged_user_id)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_content_items_project ON content_items(project_id)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_content_items_planned ON content_items(planned_for)');
      await db.execute(
          'CREATE INDEX IF NOT EXISTS idx_content_items_synced ON content_items(is_synced)');
    }
  }

  Future<void> _recreateDatabase(Database db) async {
    // Drop all tables
    await db.execute('DROP TABLE IF EXISTS sync_queue');
    await db.execute('DROP TABLE IF EXISTS comments');
    await db.execute('DROP TABLE IF EXISTS content_items');
    await db.execute('DROP TABLE IF EXISTS ticket_responsible_users');
    await db.execute('DROP TABLE IF EXISTS tickets');
    await db.execute('DROP TABLE IF EXISTS project_members');
    await db.execute('DROP TABLE IF EXISTS projects');
    await db.execute('DROP TABLE IF EXISTS users');
    await db.execute('DROP TABLE IF EXISTS ticket_statuses');
    await db.execute('DROP TABLE IF EXISTS ticket_priorities');
    await db.execute('DROP TABLE IF EXISTS ticket_types');
    await db.execute('DROP TABLE IF EXISTS app_metadata');

    // Recreate
    await _createDB(db, _databaseVersion);
  }

  // ==========================================
  // UTILITY METHODS
  // ==========================================

  // Get current logged user ID
  Future<int?> getCurrentUserId() async {
    final db = await database;
    final result = await db.query(
      'app_metadata',
      where: 'key = ?',
      whereArgs: ['current_user_id'],
    );
    if (result.isEmpty) return null;
    return int.tryParse(result.first['value'] as String);
  }

  // Set current logged user
  Future<void> setCurrentUserId(int userId) async {
    final db = await database;
    await db.insert(
      'app_metadata',
      {
        'key': 'current_user_id',
        'value': userId.toString(),
        'updated_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  // Clear user data on logout
  Future<void> clearUserData(int userId) async {
    final db = await database;
    await db.transaction((txn) async {
      await txn
          .delete('projects', where: 'logged_user_id = ?', whereArgs: [userId]);
      await txn
          .delete('tickets', where: 'logged_user_id = ?', whereArgs: [userId]);
      await txn
          .delete('comments', where: 'logged_user_id = ?', whereArgs: [userId]);
      await txn.delete('content_items',
          where: 'logged_user_id = ?', whereArgs: [userId]);
      await txn.delete('sync_queue', where: 'user_id = ?', whereArgs: [userId]);
      await txn.delete('app_metadata',
          where: 'key = ?', whereArgs: ['current_user_id']);
    });
  }

  // Clear all data (for development/testing)
  Future<void> clearAllData() async {
    final db = await database;
    await db.delete('projects');
    await db.delete('tickets');
    await db.delete('comments');
    await db.delete('content_items');
    await db.delete('sync_queue');
    await db.delete('users');
    await db.delete('project_members');
    await db.delete('ticket_responsible_users');
    await db.delete('app_metadata');
  }

  Future<void> enqueueDeleteOperation({
    required int userId,
    required String tableName,
    required int serverId,
    int priority = 10,
  }) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();

    final existing = await db.query(
      'sync_queue',
      columns: ['id'],
      where:
          'user_id = ? AND operation = ? AND table_name = ? AND server_id = ? AND status IN (?, ?, ?)',
      whereArgs: [
        userId,
        'DELETE',
        tableName,
        serverId,
        'pending',
        'processing',
        'failed',
      ],
      limit: 1,
    );

    if (existing.isNotEmpty) {
      await db.update(
        'sync_queue',
        {
          'status': 'pending',
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [existing.first['id']],
      );
      return;
    }

    await db.insert('sync_queue', {
      'user_id': userId,
      'operation': 'DELETE',
      'table_name': tableName,
      'local_id': null,
      'server_id': serverId,
      'payload': '{}',
      'created_at': now,
      'updated_at': now,
      'retry_count': 0,
      'max_retries': 3,
      'status': 'pending',
      'error_message': null,
      'priority': priority,
    });
  }

  Future<List<Map<String, Object?>>> getPendingDeleteOperations(
    int userId,
  ) async {
    final db = await database;
    return db.query(
      'sync_queue',
      where: 'user_id = ? AND operation = ? AND status IN (?, ?)',
      whereArgs: [userId, 'DELETE', 'pending', 'failed'],
      orderBy: 'priority DESC, created_at ASC',
    );
  }

  Future<void> markQueueItemProcessing(int id) async {
    final db = await database;
    await db.update(
      'sync_queue',
      {
        'status': 'processing',
        'updated_at': DateTime.now().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> markQueueItemFailed(int id, String errorMessage) async {
    final db = await database;
    await db.rawUpdate(
      '''
      UPDATE sync_queue
      SET status = 'failed',
          retry_count = retry_count + 1,
          error_message = ?,
          updated_at = ?
      WHERE id = ?
      ''',
      [
        errorMessage,
        DateTime.now().toIso8601String(),
        id,
      ],
    );
  }

  Future<void> completeQueueItem(int id) async {
    final db = await database;
    await db.delete(
      'sync_queue',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> getPendingDeleteQueueCount(int userId) async {
    final db = await database;
    final result = await db.rawQuery(
      '''
      SELECT COUNT(*) as count
      FROM sync_queue
      WHERE user_id = ?
        AND operation = 'DELETE'
        AND status IN ('pending', 'failed', 'processing')
      ''',
      [userId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  // Delete database (nuclear option)
  Future<void> deleteDatabase() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'upm_offline.db');
    await databaseFactory.deleteDatabase(path);
    _database = null;
  }

  // Close database
  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }
}
