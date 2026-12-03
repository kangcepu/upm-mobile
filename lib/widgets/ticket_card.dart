import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:upm/models/ticket_model.dart';
import 'package:upm/constants/sync_status.dart';
import 'package:upm/utils/status_colors.dart';
import 'package:upm/theme/app_theme.dart';
import 'package:upm/widgets/status_pill.dart';

class TicketCard extends StatelessWidget {
  final Ticket ticket;
  final VoidCallback onTap;
  final Function(String) onStatusChange;
  final VoidCallback? onDelete;
  final VoidCallback? onTransfer; // Transfer ticket callback
  final String? projectName; // For My Tickets screen

  const TicketCard({
    super.key,
    required this.ticket,
    required this.onTap,
    required this.onStatusChange,
    this.onDelete,
    this.onTransfer,
    this.projectName,
  });

  Widget _buildSyncStatusIcon() {
    switch (ticket.syncStatus) {
      case SyncStatus.pending:
        return Icon(Icons.schedule, size: 13, color: AppColors.light.warning);
      case SyncStatus.syncing:
        return SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(AppColors.light.accent),
          ),
        );
      case SyncStatus.error:
        return Icon(Icons.error_outline,
            size: 13, color: AppColors.light.danger);
      case SyncStatus.synced:
      default:
        if (ticket.isLocal == true) {
          return Icon(Icons.cloud_off,
              size: 13, color: AppColors.light.warning);
        }
        return const SizedBox.shrink();
    }
  }

  Color _getPriorityColor() => StatusColors.ticketPriority(ticket.priority);

  IconData _getTypeIcon() {
    switch (ticket.type.toLowerCase()) {
      case 'bug':
        return Icons.bug_report;
      case 'evolution':
        return Icons.auto_awesome_rounded;
      case 'task':
      default:
        return Icons.assignment_rounded;
    }
  }

  Color _getAvatarColor(String name) {
    const colors = [
      Color(0xFFD64545),
      Color(0xFFC2740A),
      Color(0xFF2F9E6E),
      Color(0xFF3182CE),
      Color(0xFF9F7AEA),
      Color(0xFF5E6AD2),
    ];
    final index = name.codeUnitAt(0) % colors.length;
    return colors[index];
  }

  @override
  Widget build(BuildContext context) {
    final surface = AppColors.light.surface;
    final border = AppColors.light.border;
    final onSurface = AppColors.light.textPrimary;
    final onSurfaceSubtle = AppColors.light.textSecondary;
    final accent = AppColors.light.accent;

    final hasAlert = ticket.isLocal == true ||
        ticket.syncStatus == SyncStatus.pending ||
        ticket.syncStatus == SyncStatus.error;
    final alertColor = ticket.syncStatus == SyncStatus.error
        ? AppColors.light.danger
        : AppColors.light.warning;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: hasAlert ? alertColor.withValues(alpha: 0.4) : border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: () {
            HapticFeedback.mediumImpact();
            _showActionsBottomSheet(context);
          },
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header: type icon, title, sync icon, priority pill
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(_getTypeIcon(), size: 15, color: accent),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Text(
                                  ticket.title,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w600,
                                    color: onSurface,
                                    height: 1.3,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          if (ticket.description != null &&
                              ticket.description!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              ticket.description!,
                              style: TextStyle(
                                fontSize: 12.5,
                                color: onSurfaceSubtle,
                                height: 1.35,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    _buildSyncStatusIcon(),
                    SizedBox(
                      width: 36,
                      height: 36,
                      child: IconButton(
                        tooltip: 'Ticket actions',
                        padding: EdgeInsets.zero,
                        onPressed: () => _showActionsBottomSheet(context),
                        icon: Icon(
                          Icons.more_horiz_rounded,
                          color: onSurfaceSubtle,
                          size: 20,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // Footer: tags row
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    StatusPill(
                      label: ticket.priority,
                      color: _getPriorityColor(),
                      fontSize: 11,
                    ),
                    if (projectName != null)
                      StatusPill(
                        label: projectName!,
                        color: accent,
                        icon: Icons.folder_outlined,
                        fontSize: 11,
                      ),
                    if (ticket.deadline != null)
                      StatusPill(
                        label: ticket.deadlineText,
                        color: ticket.isOverdue
                            ? AppColors.light.danger
                            : AppColors.light.textMuted,
                        icon: ticket.isOverdue
                            ? Icons.warning_rounded
                            : Icons.schedule,
                        fontSize: 11,
                      ),
                    if (ticket.responsibleUserIds != null &&
                        ticket.responsibleUserIds!.isNotEmpty)
                      _responsibleAvatars(surface),
                  ],
                ),

                if (ticket.syncStatus == SyncStatus.pending) ...[
                  const SizedBox(height: 8),
                  _syncLine(Icons.schedule, 'Will sync when online',
                      AppColors.light.warning),
                ] else if (ticket.syncStatus == SyncStatus.syncing) ...[
                  const SizedBox(height: 8),
                  _syncLine(Icons.sync, 'Syncing to server...', accent),
                ] else if (ticket.syncStatus == SyncStatus.error) ...[
                  const SizedBox(height: 8),
                  _syncLine(Icons.error_outline, 'Sync failed, will retry',
                      AppColors.light.danger),
                ] else if (ticket.isOfflineOnly) ...[
                  const SizedBox(height: 8),
                  _syncLine(Icons.cloud_off, 'Not synced to server yet',
                      AppColors.light.warning),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _responsibleAvatars(Color surface) {
    final count = ticket.responsibleUserIds!.length;
    final shown = count > 3 ? 3 : count;
    return SizedBox(
      height: 20,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ...List.generate(shown, (index) {
            final color = _getAvatarColor('User $index');
            return Container(
              margin: const EdgeInsets.only(right: 4),
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                shape: BoxShape.circle,
                border: Border.all(color: surface, width: 1.5),
              ),
              child: Center(
                child: Text('U',
                    style: TextStyle(
                        color: color,
                        fontSize: 9,
                        fontWeight: FontWeight.w700)),
              ),
            );
          }),
          if (count > 3)
            Text('+${count - 3}',
                style: TextStyle(
                    color: AppColors.light.textMuted,
                    fontSize: 10,
                    fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _syncLine(IconData icon, String text, Color color) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            style: TextStyle(
                color: color, fontSize: 11, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }

  void _showActionsBottomSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: AppColors.light.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          border: Border.all(color: AppColors.light.border),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                margin: const EdgeInsets.only(top: 10),
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.light.border,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppColors.light.accent.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(_getTypeIcon(),
                          color: AppColors.light.accent, size: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Ticket actions',
                            style: TextStyle(
                              color: AppColors.light.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            ticket.title,
                            style: TextStyle(
                                color: AppColors.light.textMuted, fontSize: 12),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  'CHANGE STATUS',
                  style: TextStyle(
                    color: AppColors.light.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(children: _buildStatusButtons(context)),
              ),
              if (onTransfer != null) ...[
                const SizedBox(height: 4),
                _actionRow(
                  context,
                  icon: Icons.swap_horiz,
                  label: 'Move to another project',
                  color: AppColors.light.accent,
                  onTap: () {
                    Navigator.pop(context);
                    onTransfer!();
                  },
                ),
              ],
              if (onDelete != null) ...[
                const SizedBox(height: 4),
                _actionRow(
                  context,
                  icon: Icons.delete_outline,
                  label: 'Delete ticket',
                  color: AppColors.light.danger,
                  onTap: () {
                    Navigator.pop(context);
                    onDelete!();
                  },
                ),
              ],
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _actionRow(BuildContext context,
      {required IconData icon,
      required String label,
      required Color color,
      required VoidCallback onTap}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withValues(alpha: 0.25)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: color, size: 18),
                const SizedBox(width: 8),
                Text(label,
                    style: TextStyle(
                        color: color,
                        fontSize: 14,
                        fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildStatusButtons(BuildContext context) {
    final statuses = [
      ('todo', 'To Do', AppColors.light.info, Icons.radio_button_unchecked),
      (
        'in_progress',
        'In Progress',
        AppColors.light.warning,
        Icons.work_outline
      ),
      ('done', 'Done', AppColors.light.success, Icons.check_circle),
    ];

    return statuses.map((status) {
      final (value, displayName, color, icon) = status;
      final isCurrentStatus = ticket.status.toLowerCase() ==
          (value == 'in_progress' ? 'in progress' : value);

      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: isCurrentStatus
                ? null
                : () {
                    HapticFeedback.selectionClick();
                    Navigator.pop(context);
                    onStatusChange(
                        value == 'in_progress' ? 'in progress' : value);
                  },
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              decoration: BoxDecoration(
                color: isCurrentStatus
                    ? color.withValues(alpha: 0.08)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isCurrentStatus
                      ? color.withValues(alpha: 0.35)
                      : AppColors.light.border,
                ),
              ),
              child: Row(
                children: [
                  Icon(icon, size: 16, color: color),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      displayName,
                      style: TextStyle(
                        color: isCurrentStatus
                            ? color
                            : AppColors.light.textPrimary,
                        fontSize: 14,
                        fontWeight:
                            isCurrentStatus ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (isCurrentStatus)
                    Icon(Icons.check, color: color, size: 16),
                ],
              ),
            ),
          ),
        ),
      );
    }).toList();
  }
}
