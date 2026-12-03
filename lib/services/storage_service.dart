import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:upm/models/user_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

class StorageService {
  static final StorageService _instance = StorageService._internal();
  factory StorageService() => _instance;
  StorageService._internal();
  
  final _storage = const FlutterSecureStorage();

  Future<void> writeToken(String token) async {
    await _storage.write(key: 'auth_token', value: token);
  }

  Future<String?> readToken() async {
    return await _storage.read(key: 'auth_token');
  }

  // Add getToken method for SyncService compatibility
  Future<String?> getToken() async {
    return await readToken();
  }

  // Add setToken method for consistency
  Future<void> setToken(String token) async {
    await writeToken(token);
  }

  Future<void> deleteToken() async {
    await _storage.delete(key: 'auth_token');
  }

  Future<void> writeUserData(User user) async {
    await _storage.write(key: 'user_data', value: jsonEncode(user.toJson()));
  }

  Future<User?> readUserData() async {
    final userDataString = await _storage.read(key: 'user_data');
    if (userDataString != null) {
      return User.fromJson(jsonDecode(userDataString));
    }
    return null;
  }

  Future<void> deleteUserData() async {
    await _storage.delete(key: 'user_data');
  }

  // Add method to get user ID for sync operations
  Future<int?> getUserId() async {
    final user = await readUserData();
    return user?.id;
  }

  // ✅ NEW: Save user role
  Future<void> saveUserRole(String role) async {
    await _storage.write(key: 'user_role', value: role);
  }

  // ✅ NEW: Get user role
  Future<String?> getUserRole() async {
    return await _storage.read(key: 'user_role');
  }

  // ✅ NEW: Save comprehensive user info
  Future<void> saveUserInfo({
    required int userId,
    required String email,
    required String role,
    String? name,
  }) async {
    await _storage.write(key: 'user_id', value: userId.toString());
    await _storage.write(key: 'user_email', value: email);
    await _storage.write(key: 'user_role', value: role);
    if (name != null) {
      await _storage.write(key: 'user_name', value: name);
    }
  }
  Future<void> saveUserPermissions(List<String> permissions) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('user_permissions', permissions);
  }

  // Ambil permissions
  Future<List<String>> getUserPermissions() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList('user_permissions') ?? [];
  }

  // ✅ NEW: Get user info
  Future<Map<String, dynamic>?> getUserInfo() async {
    final userIdStr = await _storage.read(key: 'user_id');
    final email = await _storage.read(key: 'user_email');
    final role = await _storage.read(key: 'user_role');
    final name = await _storage.read(key: 'user_name');
    
    if (userIdStr == null || email == null || role == null) {
      return null;
    }
    
    return {
      'id': int.tryParse(userIdStr) ?? 0,
      'email': email,
      'role': role,
      'name': name,
    };
  }

  // ✅ NEW: Clear user data on logout
  Future<void> clearUserData() async {
    await _storage.delete(key: 'user_id');
    await _storage.delete(key: 'user_email');
    await _storage.delete(key: 'user_role');
    await _storage.delete(key: 'user_name');
    await deleteToken();
    await deleteUserData();
  }

  // Clear all data (for logout) - Updated
  Future<void> clearAll() async {
    await clearUserData();
  }
}