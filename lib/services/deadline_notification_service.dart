// lib/services/deadline_notification_service.dart
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:permission_handler/permission_handler.dart';
import 'package:upm/models/ticket_model.dart';

class DeadlineNotificationService {
  static final DeadlineNotificationService _instance = DeadlineNotificationService._internal();
  factory DeadlineNotificationService() => _instance;
  DeadlineNotificationService._internal();

  final FlutterLocalNotificationsPlugin _notifications = FlutterLocalNotificationsPlugin();
  bool _isInitialized = false;

  /// Initialize notification service
  Future<void> initialize() async {
    if (_isInitialized) return;

    debugPrint('🔔 Initializing Deadline Notification Service...');

    // Initialize timezone database
    tz.initializeTimeZones();
    
    // Set local timezone (Indonesia - WIB)
    tz.setLocalLocation(tz.getLocation('Asia/Jakarta'));

    // Android initialization settings
    const AndroidInitializationSettings androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');

    // iOS initialization settings
    const DarwinInitializationSettings iosSettings = DarwinInitializationSettings(
      requestAlertPermission: true,
      requestBadgePermission: true,
      requestSoundPermission: true,
    );

    // Combined initialization settings
    const InitializationSettings settings = InitializationSettings(
      android: androidSettings,
      iOS: iosSettings,
    );

    // Initialize with callback for notification taps
    await _notifications.initialize(
      settings,
      onDidReceiveNotificationResponse: _onNotificationTapped,
    );

    _isInitialized = true;
    debugPrint('✅ Notification service initialized!');
  }

  /// Handle notification tap
  void _onNotificationTapped(NotificationResponse response) {
    final payload = response.payload;
    if (payload != null) {
      debugPrint('🔔 Notification tapped with payload: $payload');
      // TODO: Navigate to ticket detail
      // Format: "ticketId:projectId:ticketTitle"
      final parts = payload.split(':');
      if (parts.length >= 3) {
        final ticketId = int.tryParse(parts[0]);
        final projectId = int.tryParse(parts[1]);
        final ticketTitle = parts.sublist(2).join(':');
        
        debugPrint('Navigate to ticket: $ticketId in project: $projectId');
        // Navigation will be handled by the app's main navigator
      }
    }
  }

  /// Request notification permission (Android 13+)
  Future<bool> requestPermission() async {
    if (!_isInitialized) await initialize();

    final status = await Permission.notification.request();
    
    if (status.isGranted) {
      debugPrint('✅ Notification permission granted');
      return true;
    } else if (status.isDenied) {
      debugPrint('❌ Notification permission denied');
      return false;
    } else if (status.isPermanentlyDenied) {
      debugPrint('⚠️ Notification permission permanently denied');
      // Open app settings
      await openAppSettings();
      return false;
    }
    
    return false;
  }

  /// Check if permission is granted
  Future<bool> hasPermission() async {
    return await Permission.notification.isGranted;
  }

  /// Schedule notification for ticket deadline
  Future<void> scheduleDeadlineReminder({
    required Ticket ticket,
    required DateTime reminderTime,
    String? customMessage,
  }) async {
    if (!_isInitialized) await initialize();
    if (!await hasPermission()) {
      debugPrint('⚠️ No notification permission, skipping reminder');
      return;
    }

    if (ticket.deadline == null) {
      debugPrint('⚠️ Ticket has no deadline, skipping reminder');
      return;
    }

    // Generate unique notification ID
    final notificationId = _generateNotificationId(ticket.id, reminderTime);

    // Create notification details
    final message = customMessage ?? _generateReminderMessage(ticket, reminderTime);
    
    final androidDetails = AndroidNotificationDetails(
      'deadline_reminders', // Channel ID
      'Deadline Reminders', // Channel name
      channelDescription: 'Notifications for upcoming ticket deadlines',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
      color: _getPriorityColor(ticket.priority),
      playSound: true,
      enableVibration: true,
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    // Schedule notification
    final scheduledTime = tz.TZDateTime.from(reminderTime, tz.local);
    
    try {
      await _notifications.zonedSchedule(
        notificationId,
        _getNotificationTitle(ticket),
        message,
        scheduledTime,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        payload: '${ticket.id}:${ticket.projectId}:${ticket.title}',
      );
      
      debugPrint('✅ Scheduled reminder for ticket #${ticket.id} at $scheduledTime');
    } catch (e) {
      debugPrint('❌ Failed to schedule notification: $e');
    }
  }

  /// Schedule all deadline reminders (6 days, 2 days, 1 day before at 8 AM)
  Future<void> scheduleAllDeadlineReminders(Ticket ticket) async {
    if (!_isInitialized) await initialize();
    if (!await hasPermission()) {
      debugPrint('⚠️ No notification permission, skipping reminders');
      return;
    }

    if (ticket.deadline == null) {
      debugPrint('⚠️ Ticket has no deadline, skipping reminders');
      return;
    }

    final deadline = ticket.deadline!;
    final now = DateTime.now();

    // Cancel any existing reminders for this ticket
    await cancelTicketReminders(ticket.id);

    debugPrint('📅 Scheduling 3 reminders for ticket #${ticket.id}: ${ticket.title}');
    debugPrint('   Deadline: ${deadline.toString()}');

    // Schedule 3 reminders: 6 days, 2 days, 1 day before at 8 AM
    final reminderDays = [6, 2, 1];
    
    for (final days in reminderDays) {
      // Calculate reminder date (days before deadline at 8 AM)
      final reminderDate = DateTime(
        deadline.year,
        deadline.month,
        deadline.day,
      ).subtract(Duration(days: days));
      
      final reminderTime = DateTime(
        reminderDate.year,
        reminderDate.month,
        reminderDate.day,
        8, // 8 AM
        0,
        0,
      );

      // Only schedule if reminder time is in the future
      if (reminderTime.isAfter(now)) {
        final daysText = days == 1 ? '1 hari' : '$days hari';
        final customMessage = 'Deadline dalam $daysText! ${ticket.title}\nPriority: ${ticket.priority ?? 'Normal'}';
        
        await scheduleDeadlineReminder(
          ticket: ticket,
          reminderTime: reminderTime,
          customMessage: customMessage,
        );
        
        debugPrint('   ✅ $daysText sebelum: ${reminderTime.toString()}');
      } else {
        debugPrint('   ⏭️ Skip $days hari (sudah lewat)');
      }
    }

    debugPrint('✅ Semua reminders dijadwalkan untuk ticket #${ticket.id}');
  }

  /// Cancel all reminders for a specific ticket
  Future<void> cancelTicketReminders(int ticketId) async {
    // Generate all possible notification IDs for this ticket
    final reminderHours = [8]; // 8 AM
    
    for (final hour in reminderHours) {
      final notificationId = ticketId * 100 + hour;
      await _notifications.cancel(notificationId);
    }
    
    // Also cancel with different multipliers for 6 days, 2 days, 1 day
    for (int i = 1; i <= 3; i++) {
      final notificationId = ticketId * 1000 + i * 100 + 8;
      await _notifications.cancel(notificationId);
    }
    
    debugPrint('🗑️ Cancelled all reminders for ticket #$ticketId');
  }

  /// Schedule daily summary notification
  Future<void> scheduleDailySummary({
    required List<Ticket> tickets,
    required int hour, // 0-23
    required int minute, // 0-59
  }) async {
    if (!_isInitialized) await initialize();
    if (!await hasPermission()) return;

    if (tickets.isEmpty) {
      debugPrint('⚠️ No tickets for daily summary');
      return;
    }

    final now = tz.TZDateTime.now(tz.local);
    var scheduledTime = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      hour,
      minute,
    );

    // If time has passed today, schedule for tomorrow
    if (scheduledTime.isBefore(now)) {
      scheduledTime = scheduledTime.add(const Duration(days: 1));
    }

    final notificationId = 999999; // Fixed ID for daily summary

    // Count tickets by status
    final todayCount = tickets.where((t) {
      if (t.deadline == null) return false;
      final deadline = DateTime(t.deadline!.year, t.deadline!.month, t.deadline!.day);
      final today = DateTime(now.year, now.month, now.day);
      return deadline.isAtSameMomentAs(today);
    }).length;

    final overdueCount = tickets.where((t) => t.isOverdue).length;
    final upcomingCount = tickets.where((t) {
      if (t.deadline == null || t.isOverdue) return false;
      final deadline = DateTime(t.deadline!.year, t.deadline!.month, t.deadline!.day);
      final today = DateTime(now.year, now.month, now.day);
      final nextWeek = today.add(const Duration(days: 7));
      return deadline.isAfter(today) && deadline.isBefore(nextWeek);
    }).length;

    String title = '📊 Daily Task Summary';
    String message = '';

    if (overdueCount > 0) {
      message = '⚠️ $overdueCount overdue';
      if (todayCount > 0) message += ' • 📅 $todayCount due today';
      if (upcomingCount > 0) message += ' • ⏰ $upcomingCount upcoming';
    } else if (todayCount > 0) {
      message = '📅 $todayCount task${todayCount > 1 ? 's' : ''} due today';
      if (upcomingCount > 0) message += ' • ⏰ $upcomingCount upcoming';
    } else if (upcomingCount > 0) {
      message = '⏰ $upcomingCount task${upcomingCount > 1 ? 's' : ''} due this week';
    } else {
      message = '✅ All caught up! No urgent tasks';
    }

    const androidDetails = AndroidNotificationDetails(
      'daily_summary',
      'Daily Summary',
      channelDescription: 'Daily summary of your tasks',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
      icon: '@mipmap/ic_launcher',
      styleInformation: BigTextStyleInformation(''),
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    try {
      await _notifications.zonedSchedule(
        notificationId,
        title,
        message,
        scheduledTime,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation: UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time, // Repeat daily
      );
      
      debugPrint('✅ Scheduled daily summary at ${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}');
    } catch (e) {
      debugPrint('❌ Failed to schedule daily summary: $e');
    }
  }

  /// Show immediate notification
  Future<void> showImmediateNotification({
    required String title,
    required String message,
    int? ticketId,
    int? projectId,
  }) async {
    if (!_isInitialized) await initialize();
    if (!await hasPermission()) return;

    const androidDetails = AndroidNotificationDetails(
      'immediate_notifications',
      'Immediate Notifications',
      channelDescription: 'Important notifications that appear immediately',
      importance: Importance.high,
      priority: Priority.high,
      icon: '@mipmap/ic_launcher',
    );

    const iosDetails = DarwinNotificationDetails(
      presentAlert: true,
      presentBadge: true,
      presentSound: true,
    );

    const details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );

    final payload = ticketId != null && projectId != null 
        ? '$ticketId:$projectId:notification'
        : null;

    await _notifications.show(
      DateTime.now().millisecondsSinceEpoch % 100000,
      title,
      message,
      details,
      payload: payload,
    );
  }

  /// Cancel specific notification
  Future<void> cancelNotification(int notificationId) async {
    await _notifications.cancel(notificationId);
    debugPrint('🗑️ Cancelled notification: $notificationId');
  }

  /// Cancel all notifications
  Future<void> cancelAllNotifications() async {
    await _notifications.cancelAll();
    debugPrint('🗑️ Cancelled all notifications');
  }

  /// Get pending notifications
  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    return await _notifications.pendingNotificationRequests();
  }

  // ==================== HELPER METHODS ====================

  /// Generate unique notification ID
  int _generateNotificationId(int ticketId, DateTime reminderTime) {
    // Create unique ID: ticketId * 10000 + dayOfYear * 10 + hour
    // This ensures each reminder (different dates) gets unique ID
    final dayOfYear = reminderTime.difference(DateTime(reminderTime.year, 1, 1)).inDays;
    return (ticketId * 10000 + dayOfYear * 10 + reminderTime.hour) % 2147483647; // Max int32
  }

  /// Generate notification title
  String _getNotificationTitle(Ticket ticket) {
    if (ticket.isOverdue) {
      return '⚠️ Overdue: ${ticket.title}';
    }
    
    final now = DateTime.now();
    final deadline = ticket.deadline!;
    final difference = deadline.difference(now);
    
    if (difference.inHours < 24) {
      return '🔔 Due Today: ${ticket.title}';
    } else if (difference.inDays == 1) {
      return '⏰ Due Tomorrow: ${ticket.title}';
    } else {
      return '📅 Upcoming: ${ticket.title}';
    }
  }

  /// Generate reminder message
  String _generateReminderMessage(Ticket ticket, DateTime reminderTime) {
    final deadline = ticket.deadline!;
    final now = DateTime.now();
    final difference = deadline.difference(now);
    
    if (ticket.isOverdue) {
      final overdueDays = now.difference(deadline).inDays;
      return 'This task is overdue by $overdueDays day${overdueDays > 1 ? 's' : ''}!';
    } else if (difference.inHours < 1) {
      return 'Due in less than 1 hour! Priority: ${ticket.priority ?? 'Normal'}';
    } else if (difference.inHours < 24) {
      final hours = difference.inHours;
      return 'Due in $hours hour${hours > 1 ? 's' : ''}! Priority: ${ticket.priority ?? 'Normal'}';
    } else if (difference.inDays == 1) {
      return 'Due tomorrow! Priority: ${ticket.priority ?? 'Normal'}';
    } else {
      final days = difference.inDays;
      return 'Due in $days day${days > 1 ? 's' : ''}! Priority: ${ticket.priority ?? 'Normal'}';
    }
  }

  /// Get color based on priority
  Color _getPriorityColor(String? priority) {
    switch (priority?.toLowerCase()) {
      case 'high':
      case 'urgent':
        return const Color(0xFFDC2626); // Red
      case 'medium':
      case 'normal':
        return const Color(0xFFF59E0B); // Amber
      case 'low':
        return const Color(0xFF3B82F6); // Blue
      default:
        return const Color(0xFF6B7280); // Gray
    }
  }
}