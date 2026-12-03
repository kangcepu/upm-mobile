import 'package:flutter/material.dart';
import 'package:upm/constants/sync_status.dart';
import 'package:upm/theme/app_theme.dart';
import 'package:upm/widgets/status_pill.dart';

class ProjectCardDark extends StatelessWidget {
  final String name;
  final int totalTickets;
  final double progress; // 0..1
  final DateTime updatedAt;
  final bool isLoading;
  final bool? isOffline;
  final SyncStatus? syncStatusEnum;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  const ProjectCardDark({
    super.key,
    required this.name,
    required this.totalTickets,
    required this.progress,
    required this.updatedAt,
    this.isLoading = false,
    this.isOffline,
    this.syncStatusEnum,
    required this.onTap,
    this.onEdit,
    this.onDelete,
  });

  String _initials(String s) {
    final parts = s.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return s.isEmpty
          ? '?'
          : s.substring(0, s.length >= 2 ? 2 : 1).toUpperCase();
    }
    return (parts[0].isNotEmpty ? parts[0][0] : '?').toUpperCase() +
        (parts[1].isNotEmpty ? parts[1][0] : '').toUpperCase();
  }

  Color _avatarColor(String s) {
    const palette = [
      Color(0xFF2F9E6E), // green
      Color(0xFFC2740A), // amber
      Color(0xFF3182CE), // blue
      Color(0xFF5E6AD2), // indigo (accent)
      Color(0xFFD64545), // red
      Color(0xFF9F7AEA), // purple
    ];
    final h = s.codeUnits.fold<int>(0, (a, b) => (a + b) & 0x7fffffff);
    return palette[h % palette.length];
  }

  Color _getSyncStatusColor() {
    switch (syncStatusEnum) {
      case SyncStatus.pending:
        return const Color(0xFFC2740A);
      case SyncStatus.syncing:
        return AppColors.light.accent;
      case SyncStatus.conflict:
        return const Color(0xFFBD8B00);
      case SyncStatus.error:
        return AppColors.light.danger;
      case SyncStatus.synced:
      default:
        return AppColors.light.success;
    }
  }

  Widget _buildSyncStatusIcon() {
    switch (syncStatusEnum) {
      case SyncStatus.pending:
        return Icon(Icons.schedule, size: 15, color: _getSyncStatusColor());
      case SyncStatus.syncing:
        return SizedBox(
          width: 14,
          height: 14,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(_getSyncStatusColor()),
          ),
        );
      case SyncStatus.conflict:
        return Icon(Icons.sync_problem, size: 15, color: _getSyncStatusColor());
      case SyncStatus.error:
        return Icon(Icons.error_outline,
            size: 15, color: _getSyncStatusColor());
      case SyncStatus.synced:
      default:
        if (isOffline == true) {
          return const Icon(Icons.cloud_off,
              size: 15, color: Color(0xFFC2740A));
        }
        return const SizedBox.shrink();
    }
  }

  String _updatedLabel() {
    final difference = DateTime.now().difference(updatedAt.toLocal());
    if (difference.isNegative || difference.inMinutes < 1) return 'just now';
    if (difference.inMinutes < 60) return '${difference.inMinutes} min ago';
    if (difference.inHours < 24) return '${difference.inHours} hr ago';
    if (difference.inDays < 7) return '${difference.inDays} days ago';
    final day = updatedAt.toLocal().day.toString().padLeft(2, '0');
    final month = updatedAt.toLocal().month.toString().padLeft(2, '0');
    return '$day/$month/${updatedAt.toLocal().year}';
  }

  @override
  Widget build(BuildContext context) {
    final percent = (progress.clamp(0, 1) * 100).round();
    final done = (progress.clamp(0, 1) * totalTickets).round();
    final remaining = (totalTickets - done).clamp(0, totalTickets);

    late String chipText;
    late Color chipColor;

    final hasAlert = isOffline == true ||
        syncStatusEnum == SyncStatus.pending ||
        syncStatusEnum == SyncStatus.conflict ||
        syncStatusEnum == SyncStatus.error;

    if (syncStatusEnum != null && syncStatusEnum != SyncStatus.synced) {
      chipText = switch (syncStatusEnum!) {
        SyncStatus.pending => 'Waiting to sync',
        SyncStatus.syncing => 'Syncing',
        SyncStatus.conflict => 'Data conflict',
        SyncStatus.error => 'Sync failed',
        SyncStatus.synced => 'Synced',
      };
      chipColor = _getSyncStatusColor();
    } else if (isOffline == true) {
      chipText = 'Not synced';
      chipColor = const Color(0xFFC2740A);
    } else if (totalTickets > 0 && percent >= 100) {
      chipText = 'Completed';
      chipColor = AppColors.light.success;
    } else if (totalTickets == 0 || percent == 0) {
      chipText = totalTickets == 0 ? 'No tasks' : 'Not started';
      chipColor = AppColors.light.textMuted;
    } else {
      chipText = 'In progress';
      chipColor = AppColors.light.info;
    }

    final surface = AppColors.light.surface;
    final border = AppColors.light.border;
    final onSurface = AppColors.light.textPrimary;
    final onSurfaceSubtle = AppColors.light.textSecondary;
    final avatarColor = _avatarColor(name);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: hasAlert ? chipColor.withValues(alpha: 0.4) : border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: avatarColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _initials(name),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: avatarColor,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: onSurface,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '$totalTickets tasks · updated ${_updatedLabel()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: onSurfaceSubtle,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildSyncStatusIcon(),
                    if (onEdit != null || onDelete != null)
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        onSelected: (v) {
                          if (v == 'edit' && onEdit != null) onEdit!();
                          if (v == 'delete' && onDelete != null) onDelete!();
                        },
                        itemBuilder: (_) => [
                          if (onEdit != null)
                            PopupMenuItem(
                              value: 'edit',
                              child: Row(
                                children: [
                                  Icon(Icons.edit_outlined,
                                      color: AppColors.light.accent, size: 18),
                                  const SizedBox(width: 12),
                                  Text('Edit project',
                                      style: TextStyle(color: onSurface)),
                                ],
                              ),
                            ),
                          if (onDelete != null)
                            PopupMenuItem(
                              value: 'delete',
                              child: Row(
                                children: [
                                  Icon(Icons.delete_outline,
                                      color: AppColors.light.danger, size: 18),
                                  const SizedBox(width: 12),
                                  Text('Delete project',
                                      style: TextStyle(color: onSurface)),
                                ],
                              ),
                            ),
                        ],
                        icon: Icon(Icons.more_horiz,
                            color: onSurfaceSubtle, size: 18),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(left: 44),
                  child: Row(
                    children: [
                      StatusPill(label: chipText, color: chipColor),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '$done done · $remaining remaining',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: onSurfaceSubtle,
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      if (isLoading)
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                                AppColors.light.accent),
                          ),
                        )
                      else
                        Text(
                          '$percent%',
                          style: TextStyle(
                            color: onSurface,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Padding(
                  padding: const EdgeInsets.only(left: 44),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: isLoading ? null : progress.clamp(0, 1),
                      minHeight: 4,
                      backgroundColor: AppColors.light.surfaceAlt,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        hasAlert ? chipColor : AppColors.light.accent,
                      ),
                    ),
                  ),
                ),
                if (hasAlert) ...[
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(left: 44),
                    child: Text(
                      _alertMessage(),
                      style: TextStyle(
                        color: chipColor,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _alertMessage() {
    switch (syncStatusEnum) {
      case SyncStatus.pending:
        return 'Will sync when the device is back online';
      case SyncStatus.conflict:
        return 'Different changes exist on the server and device';
      case SyncStatus.error:
        return 'Sync failed and will be retried';
      default:
        return isOffline == true
            ? 'This project is not saved on the server yet'
            : '';
    }
  }
}
