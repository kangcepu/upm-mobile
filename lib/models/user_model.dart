class User {
  final int id;
  final int serverId;
  final String name;
  final String? username;
  final String email;
  final String? phoneNumber;
  final String? employeeCode;
  final String? employeeFullname;
  final String? avatarUrl;
  final String role;
  final List<String> permissions;
  final bool mustChangePassword;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastSyncedAt;

  User({
    required this.id,
    required this.serverId,
    required this.name,
    this.username,
    required this.email,
    this.phoneNumber,
    this.employeeCode,
    this.employeeFullname,
    this.avatarUrl,
    required this.role,
    this.permissions = const [],
    this.mustChangePassword = false,
    this.createdAt,
    this.updatedAt,
    this.lastSyncedAt,
  });

  factory User.fromApiJson(Map<String, dynamic> json) {
    String? parsedRole;

    if (json['role'] != null) {
      parsedRole = json['role'].toString();
    } else if (json['roles'] != null &&
        json['roles'] is List &&
        json['roles'].isNotEmpty) {
      final firstRole = json['roles'][0];
      if (firstRole is Map<String, dynamic>) {
        parsedRole = firstRole['name']?.toString();
      } else {
        parsedRole = firstRole.toString();
      }
    }

    List<String> perms = [];
    if (json['permissions'] != null && json['permissions'] is List) {
      perms = (json['permissions'] as List).map((e) => e.toString()).toList();
    }

    if (parsedRole != null) {
      parsedRole = _normalizeRole(parsedRole);
    }

    final rawId = json['id'];
    final serverIdFromApi = rawId is int
        ? rawId
        : int.tryParse(rawId?.toString() ?? '') ?? 0;

    return User(
      id: serverIdFromApi,
      serverId: serverIdFromApi,
      name: json['name']?.toString() ?? '',
      username: json['username']?.toString(),
      email: json['email']?.toString() ?? '',
      phoneNumber: json['wa']?.toString(),
      employeeCode: json['employee_code']?.toString(),
      employeeFullname: json['employee_fullname']?.toString(),
      avatarUrl: json['avatar_url']?.toString(),
      role: parsedRole ?? 'member',
      permissions: perms,
      mustChangePassword: json['must_change_password'] == true,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString())
          : DateTime.now(),
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'].toString())
          : DateTime.now(),
      lastSyncedAt: DateTime.now(),
    );
  }

  factory User.fromDatabase(Map<String, dynamic> db) {
    return User(
      id: db['id'] is int ? db['id'] as int : int.tryParse('${db['id']}') ?? 0,
      serverId: db['server_id'] is int
          ? db['server_id'] as int
          : int.tryParse('${db['server_id']}') ?? 0,
      name: db['name']?.toString() ?? '',
      username: db['username']?.toString(),
      email: db['email']?.toString() ?? '',
      phoneNumber: db['wa']?.toString(),
      employeeCode: db['employee_code']?.toString(),
      employeeFullname: db['employee_fullname']?.toString(),
      avatarUrl: db['avatar_url']?.toString(),
      role: db['role']?.toString() ?? 'member',
      permissions: const [],
      mustChangePassword:
          db['must_change_password'] == 1 || db['must_change_password'] == true,
      createdAt: db['created_at'] != null
          ? DateTime.tryParse(db['created_at'].toString())
          : null,
      updatedAt: db['updated_at'] != null
          ? DateTime.tryParse(db['updated_at'].toString())
          : null,
      lastSyncedAt: db['last_synced_at'] != null
          ? DateTime.tryParse(db['last_synced_at'].toString())
          : null,
    );
  }

  factory User.fromJson(Map<String, dynamic> json) {
    return User.fromApiJson(json);
  }

  Map<String, dynamic> toDatabase() {
    return {
      if (id != 0) 'id': id,
      'server_id': serverId,
      'name': name,
      'email': email,
      'role': role,
      'created_at':
          createdAt?.toIso8601String() ?? DateTime.now().toIso8601String(),
      'updated_at':
          updatedAt?.toIso8601String() ?? DateTime.now().toIso8601String(),
      'last_synced_at': lastSyncedAt?.toIso8601String(),
    };
  }

  Map<String, dynamic> toJson() {
    return {
      'id': serverId,
      'name': name,
      'username': username,
      'email': email,
      'wa': phoneNumber,
      'employee_code': employeeCode,
      'employee_fullname': employeeFullname,
      'avatar_url': avatarUrl,
      'role': role,
      'permissions': permissions,
      'must_change_password': mustChangePassword,
      if (createdAt != null) 'created_at': createdAt!.toIso8601String(),
      if (updatedAt != null) 'updated_at': updatedAt!.toIso8601String(),
    };
  }

  User copyWith({
    int? id,
    int? serverId,
    String? name,
    String? username,
    String? email,
    String? phoneNumber,
    String? employeeCode,
    String? employeeFullname,
    String? avatarUrl,
    String? role,
    List<String>? permissions,
    bool? mustChangePassword,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? lastSyncedAt,
  }) {
    return User(
      id: id ?? this.id,
      serverId: serverId ?? this.serverId,
      name: name ?? this.name,
      username: username ?? this.username,
      email: email ?? this.email,
      phoneNumber: phoneNumber ?? this.phoneNumber,
      employeeCode: employeeCode ?? this.employeeCode,
      employeeFullname: employeeFullname ?? this.employeeFullname,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      role: role ?? this.role,
      permissions: permissions ?? this.permissions,
      mustChangePassword: mustChangePassword ?? this.mustChangePassword,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  static String _normalizeRole(String apiRole) {
    final role = apiRole.toLowerCase();
    if (role == 'administrator') return 'admin';
    return role;
  }
}
