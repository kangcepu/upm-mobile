// lib/services/notification_scheduler.dart
import 'package:flutter/material.dart';
import 'package:upm/models/ticket_model.dart';
import 'package:upm/services/deadline_notification_service.dart';
import 'package:upm/services/sync_service.dart';

class NotificationScheduler {
  static final NotificationScheduler _instance = NotificationScheduler._internal();
  factory NotificationScheduler() => _instance;
  NotificationScheduler._internal();

  final DeadlineNotificationService _notificationService = DeadlineNotificationService();
  final SyncService _syncService = SyncService();

  /// Schedule all reminders for user's tickets
  Future<void> scheduleAllReminders() async {
    debugPrint('📅 Scheduling all deadline reminders...');

    try {
      // Cancel existing notifications first
      await _notificationService.cancelAllNotifications();
      
      // Get all tickets from all projects
      final projects = await _syncService.getProjects();
      List<Ticket> allTickets = [];

      for (var project in projects) {
        try {
          final tickets = await _syncService.getTickets(project.id);
          allTickets.addAll(tickets);
        } catch (e) {
          debugPrint('Error loading tickets for project ${project.name}: $e');
        }
      }

      // Filter tickets with deadlines
      final ticketsWithDeadlines = allTickets
          .where((ticket) => ticket.deadline != null)
          .toList();

      debugPrint('Found ${ticketsWithDeadlines.length} tickets with deadlines');

      // Schedule reminders for each ticket
      int scheduled = 0;
      for (var ticket in ticketsWithDeadlines) {
        final reminders = await _scheduleTicketReminders(ticket);
        scheduled += reminders;
      }

      // Schedule daily summary
      await _scheduleDailySummaries(ticketsWithDeadlines);

      debugPrint('✅ Scheduled $scheduled reminders for ${ticketsWithDeadlines.length} tickets');
    } catch (e) {
      debugPrint('❌ Error scheduling reminders: $e');
    }
  }

  /// Schedule reminders for a single ticket
  Future<int> _scheduleTicketReminders(Ticket ticket) async {
    if (ticket.deadline == null) return 0;

    final deadline = ticket.deadline!;
    final now = DateTime.now();

    // Skip if deadline has passed
    if (deadline.isBefore(now)) {
      debugPrint('⏭️ Skipping ticket #${ticket.id} - deadline passed');
      return 0;
    }

    // ✅ SIMPLE: 6 hari, 2 hari, 1 hari sebelum deadline pukul 08:00
    // Pakai method dari DeadlineNotificationService
    await _notificationService.scheduleAllDeadlineReminders(ticket);
    
    debugPrint('✅ Scheduled 3 reminders (6d, 2d, 1d at 8 AM) for ticket #${ticket.id}');
    
    return 3; // Always 3 reminders (if not skipped)
  }

  /// Schedule daily summaries at 9 AM only
  Future<void> _scheduleDailySummaries(List<Ticket> tickets) async {
    // ✅ Single morning summary at 9:00 AM
    await _notificationService.scheduleDailySummary(
      tickets: tickets,
      hour: 9,
      minute: 0,
    );

    debugPrint('✅ Scheduled daily summary at 09:00');
  }

  /// Schedule reminders for newly created ticket
  Future<void> scheduleForNewTicket(Ticket ticket) async {
    debugPrint('📅 Scheduling reminders for new ticket #${ticket.id}');
    
    if (ticket.deadline == null) {
      debugPrint('⏭️ Ticket has no deadline, skipping');
      return;
    }

    final scheduled = await _scheduleTicketReminders(ticket);
    debugPrint('✅ Scheduled $scheduled reminders for ticket #${ticket.id}');
  }

  /// Cancel reminders for a ticket
  Future<void> cancelTicketReminders(int ticketId) async {
    debugPrint('🗑️ Cancelling reminders for ticket #$ticketId');
    
    // ✅ Use method from DeadlineNotificationService
    await _notificationService.cancelTicketReminders(ticketId);
  }

  /// Refresh all reminders (call after sync)
  Future<void> refreshReminders() async {
    debugPrint('🔄 Refreshing all reminders...');
    await scheduleAllReminders();
  }

  /// Get reminder statistics
  Future<Map<String, dynamic>> getReminderStats() async {
    final pending = await _notificationService.getPendingNotifications();
    
    return {
      'total_pending': pending.length,
      'pending_notifications': pending.map((n) => {
        'id': n.id,
        'title': n.title,
        'body': n.body,
      }).toList(),
    };
  }

  /// Test notification (for debugging)
  Future<void> sendTestNotification() async {
    await _notificationService.showImmediateNotification(
      title: '🧪 Test Notification',
      message: 'Deadline notifications are working! ✅',
    );
  }
}