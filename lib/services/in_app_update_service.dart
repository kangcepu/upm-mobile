// lib/services/in_app_update_service.dart
import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:upm/services/deadline_notification_service.dart';

class InAppUpdateService {
  static final InAppUpdateService _instance = InAppUpdateService._internal();
  factory InAppUpdateService() => _instance;
  InAppUpdateService._internal();

  final DeadlineNotificationService _notificationService = DeadlineNotificationService();

  /// Check for updates with notification support
  Future<void> checkForUpdate(BuildContext context, {bool showNotification = true}) async {
    try {
      debugPrint('🔍 Checking for app updates...');
      
      // Check if update is available
      final AppUpdateInfo updateInfo = await InAppUpdate.checkForUpdate();
      
      debugPrint('Update available: ${updateInfo.updateAvailability}');
      debugPrint('Immediate update allowed: ${updateInfo.immediateUpdateAllowed}');
      debugPrint('Flexible update allowed: ${updateInfo.flexibleUpdateAllowed}');
      
      if (updateInfo.updateAvailability == UpdateAvailability.updateAvailable) {
        // Update is available!
        debugPrint('✅ Update available!');
        
        // Show notification if enabled
        if (showNotification) {
          await _showUpdateNotification();
        }
        
        // Try immediate update first (for critical updates)
        if (updateInfo.immediateUpdateAllowed) {
          await _performImmediateUpdate();
        } 
        // Otherwise, offer flexible update
        else if (updateInfo.flexibleUpdateAllowed) {
          await _performFlexibleUpdate(context);
        }
      } else {
        debugPrint('✅ App is up to date!');
      }
    } catch (e) {
      debugPrint('❌ Error checking for updates: $e');
      // Don't show error to user - silent fail for better UX
    }
  }

  /// Show local notification when update is available
  Future<void> _showUpdateNotification() async {
    try {
      await _notificationService.showImmediateNotification(
        title: 'Update Available!',
        message: 'Versi baru UPM siap. Tap untuk update!',
      );
      debugPrint('🔔 Update notification shown');
    } catch (e) {
      debugPrint('⚠️ Failed to show update notification: $e');
    }
  }

  /// Immediate update - User must update before continuing
  Future<void> _performImmediateUpdate() async {
    try {
      debugPrint('🚀 Starting immediate update...');
      await InAppUpdate.performImmediateUpdate();
      debugPrint('✅ Immediate update completed!');
    } catch (e) {
      debugPrint('❌ Immediate update failed: $e');
    }
  }

  /// Flexible update - User can continue using app while downloading
  Future<void> _performFlexibleUpdate(BuildContext context) async {
    try {
      debugPrint('⬇️ Starting flexible update...');
      
      // Start the update
      await InAppUpdate.startFlexibleUpdate();
      
      debugPrint('✅ Flexible update download started!');
      
      // Show a snackbar to inform user
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    strokeWidth: 2,
                  ),
                ),
                const SizedBox(width: 16),
                const Expanded(
                  child: Text(
                    'Downloading update...',
                    style: TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFF3B82F6),
            duration: const Duration(seconds: 3),
          ),
        );
      }
      
      // After download completes, show install dialog
      await _completeFlexibleUpdate(context);
    } catch (e) {
      debugPrint('❌ Flexible update failed: $e');
    }
  }

  /// Complete flexible update by installing
  Future<void> _completeFlexibleUpdate(BuildContext context) async {
    try {
      // Wait a bit for download to complete
      await Future.delayed(const Duration(seconds: 2));
      
      debugPrint('📦 Completing flexible update...');
      
      if (context.mounted) {
        // Show dialog to install
        final shouldInstall = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF3B82F6), Color(0xFF2563EB)],
                    ),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.system_update_rounded,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Update Ready',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Update has been downloaded successfully!',
                  style: TextStyle(fontSize: 15),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3B82F6).withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.info_outline_rounded,
                        color: Color(0xFF3B82F6),
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'The app will restart to complete installation.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Colors.grey[700],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(
                  'Later',
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.pop(context, true),
                icon: const Icon(Icons.refresh_rounded, size: 20),
                label: const Text(
                  'Install Now',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF3B82F6),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                  elevation: 0,
                ),
              ),
            ],
          ),
        );
        
        if (shouldInstall == true) {
          debugPrint('🔄 Installing update...');
          
          // Show notification that update is installing
          await _notificationService.showImmediateNotification(
            title: '🔄 Installing Update',
            message: 'UPM is being updated. App will restart...',
          );
          
          await InAppUpdate.completeFlexibleUpdate();
          debugPrint('✅ Update installed! App will restart.');
        } else {
          debugPrint('⏭️ User postponed update installation');
        }
      }
    } catch (e) {
      debugPrint('❌ Failed to complete flexible update: $e');
    }
  }

  /// Force check for update with user feedback
  Future<void> checkForUpdateWithFeedback(BuildContext context) async {
    try {
      // Show loading
      if (context.mounted) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (context) => Center(
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Checking for updates...'),
                ],
              ),
            ),
          ),
        );
      }
      
      final AppUpdateInfo updateInfo = await InAppUpdate.checkForUpdate();
      
      if (context.mounted) {
        Navigator.pop(context); // Close loading
      }
      
      if (updateInfo.updateAvailability == UpdateAvailability.updateAvailable) {
        // Show notification
        await _notificationService.showImmediateNotification(
          title: '🎉 Update Available!',
          message: 'New version is ready. Tap to update!',
        );
        
        await checkForUpdate(context, showNotification: false);
      } else {
        // Show "already up to date" message
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_circle_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Text(
                    'App is up to date!',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ],
              ),
              backgroundColor: const Color(0xFF10B981),
              duration: const Duration(seconds: 2),
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          );
        }
      }
    } catch (e) {
      debugPrint('❌ Error checking for updates: $e');
      
      if (context.mounted) {
        Navigator.pop(context); // Close loading if open
        
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  color: Colors.white,
                  size: 20,
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Unable to check for updates',
                    style: TextStyle(fontSize: 14),
                  ),
                ),
              ],
            ),
            backgroundColor: const Color(0xFFEF4444),
            duration: const Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      }
    }
  }
}