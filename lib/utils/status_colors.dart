import 'package:flutter/material.dart';
import 'package:upm/theme/app_theme.dart';

/// Single source of truth for ticket status/priority colors, replacing the
/// switch statements that used to be duplicated across
/// `ticket_detail_page.dart`, `my_tickets_screen.dart` and `ticket_card.dart`.
class StatusColors {
  StatusColors._();

  static Color ticketStatus(String? status) {
    switch ((status ?? 'todo').toLowerCase()) {
      case 'done':
        return AppColors.light.success;
      case 'in progress':
      case 'in_progress':
        return AppColors.light.warning;
      case 'todo':
      default:
        return AppColors.light.info;
    }
  }

  static Color ticketPriority(String? priority) {
    switch ((priority ?? 'normal').toLowerCase()) {
      case 'high':
      case 'urgent':
        return AppColors.light.danger;
      case 'medium':
      case 'normal':
        return AppColors.light.warning;
      case 'low':
        return AppColors.light.info;
      default:
        return AppColors.light.textMuted;
    }
  }
}
