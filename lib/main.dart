import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:upm/screens/auth_check_screen.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/services/database_helper.dart';
import 'package:upm/services/deadline_notification_service.dart';
import 'package:upm/services/storage_service.dart';
import 'package:upm/services/sync_service.dart';
import 'package:upm/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  debugPrint('UPM_BUILD=api-routing-fix-v7-2026-03-12');
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
  ));

  await _setupApiService();

  try {
    debugPrint('Initializing Database...');
    await DatabaseHelper.instance.database;
    debugPrint('Database initialized');
  } catch (e) {
    debugPrint('Failed to initialize Database: $e');
  }

  try {
    debugPrint('Initializing Notification Service...');
    await DeadlineNotificationService().initialize();
    debugPrint('Notification service ready');
  } catch (e) {
    debugPrint('Failed to initialize NotificationService: $e');
  }

  try {
    debugPrint('Initializing SyncService...');
    await SyncService.instance.initialize();

    final storageService = StorageService();
    final token = await storageService.readToken();
    if (token != null) {
      debugPrint('User authenticated, sync service ready');
    } else {
      debugPrint('No auth token, sync will start after login');
    }
  } catch (e) {
    debugPrint('Failed to initialize SyncService: $e');
  }

  runApp(const MyApp());
}

Future<void> _setupApiService() async {
  const selected = 'https://upm.padmoasm.com/api';
  debugPrint('API selected: $selected (single-endpoint mode)');
  ApiService().initialize(selected);
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'UPM Mobile - Offline First',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const AuthCheckScreen(),
    );
  }
}
