import 'package:flutter/foundation.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/services/database_helper.dart';
import 'package:upm/services/storage_service.dart';
import 'package:upm/services/sync_service.dart'; // ✅ TAMBAH

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  User? currentUser;
  String? token;

  bool hasPermission(String permission) {
    return currentUser?.permissions.contains(permission) ?? false;
  }

  // ✅ UPDATE: Save user ID ke database helper
  Future<void> login(User user, String authToken) async {
    currentUser = user;
    token = authToken;

    final storage = StorageService();
    await storage.writeToken(authToken);
    await storage.writeUserData(user);
    await storage.saveUserInfo(
      userId: user.id,
      email: user.email,
      role: user.role,
      name: user.name,
    );
    
    if (user.permissions.isNotEmpty) {
      await storage.saveUserPermissions(user.permissions);
    }

    // ✅ TAMBAH: Set current user ID di database
    await DatabaseHelper.instance.setCurrentUserId(user.id);
    debugPrint('✅ User logged in: ${user.id}');
    
    // ✅ TAMBAH: Start auto sync
    SyncService.instance.startAutoSync();
  }

  // ✅ UPDATE: Clear dengan user ID
  Future<void> logout() async {
    try {
      // ✅ UBAH: Get user ID first
      final userId = await DatabaseHelper.instance.getCurrentUserId();
      
      // Stop auto sync
      SyncService.instance.stopAutoSync();
      
      // Clear user-specific data
      if (userId != null) {
        await DatabaseHelper.instance.clearUserData(userId);
      }
      
      await StorageService().clearAll();
      
      currentUser = null;
      token = null;
      
      debugPrint('✅ AuthService: All local data cleared on logout');
    } catch (e) {
      debugPrint('❌ AuthService: Error clearing data: $e');
    }
  }
}