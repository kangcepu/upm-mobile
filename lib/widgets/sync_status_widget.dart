// widgets/sync_status_widget.dart
import 'package:flutter/material.dart';
import 'package:upm/services/sync_service.dart';

class SyncStatusWidget extends StatefulWidget {
  final String token;

  const SyncStatusWidget({super.key, required this.token});

  @override
  State<SyncStatusWidget> createState() => _SyncStatusWidgetState();
}

class _SyncStatusWidgetState extends State<SyncStatusWidget> {
  final _syncService = SyncService.instance;
  Map<String, int>? _syncStatus;
  bool _isOnline = true;
  bool _isSyncing = false;

  @override
  void initState() {
    super.initState();
    _loadSyncStatus();
    _checkConnectivity();

    // Refresh status every 30 seconds
    _startPeriodicRefresh();
  }

  void _startPeriodicRefresh() {
    Future.delayed(const Duration(seconds: 30), () {
      if (mounted) {
        _loadSyncStatus();
        _startPeriodicRefresh();
      }
    });
  }

  Future<void> _loadSyncStatus() async {
    try {
      final stats = await _syncService.getSyncStats();
      final online = await _syncService.isOnline();
      if (mounted) {
        setState(() {
          _syncStatus = {
            'pending_operations': stats['total'] ?? 0,
            'offline_projects': stats['pending_projects'] ?? 0,
            'offline_tickets': stats['pending_tickets'] ?? 0,
            'offline_comments': stats['pending_comments'] ?? 0,
          };
          _isOnline = online;
        });
      }
    } catch (e) {
      debugPrint('Failed to load sync status: $e');
    }
  }

  Future<void> _checkConnectivity() async {
    try {
      final online = await _syncService.isOnline();
      if (mounted) {
        setState(() => _isOnline = online);
      }
    } catch (e) {
      debugPrint('Failed to check connectivity: $e');
    }
  }

  Future<void> _triggerManualSync() async {
    if (_isSyncing) return;

    setState(() => _isSyncing = true);

    try {
      await _syncService.syncAll(force: true);
      await _loadSyncStatus();
      final pendingAfterSync = _syncStatus?['pending_operations'] ?? 0;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              pendingAfterSync > 0
                  ? 'Masih ada $pendingAfterSync item pending, akan dicoba lagi otomatis'
                  : 'Sync completed successfully',
            ),
            backgroundColor: pendingAfterSync > 0
                ? const Color(0xFFED8936)
                : const Color(0xFF48BB78),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Sync failed: $e'),
            backgroundColor: const Color(0xFFF56565),
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSyncing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_syncStatus == null) {
      return const SizedBox.shrink();
    }

    final pendingCount = _syncStatus!['pending_operations'] ?? 0;
    final offlineProjects = _syncStatus!['offline_projects'] ?? 0;
    final offlineTickets = _syncStatus!['offline_tickets'] ?? 0;
    final offlineComments = _syncStatus!['offline_comments'] ?? 0;

    final totalOfflineItems =
        offlineProjects + offlineTickets + offlineComments;

    // Don't show if everything is synced and online
    if (pendingCount == 0 && totalOfflineItems == 0 && _isOnline) {
      return const SizedBox.shrink();
    }

    // Determine status and colors
    Color bgColor;
    Color textColor;
    IconData icon;
    String statusText;

    if (!_isOnline) {
      bgColor = const Color(0xFFED8936); // orange
      textColor = Colors.white;
      icon = Icons.cloud_off;
      statusText = pendingCount > 0
          ? 'Offline - $pendingCount items pending'
          : 'Offline mode';
    } else if (_isSyncing) {
      bgColor = const Color(0xFF4299E1); // blue
      textColor = Colors.white;
      icon = Icons.cloud_sync;
      statusText = 'Syncing...';
    } else if (pendingCount > 0) {
      bgColor = const Color(0xFF4299E1); // blue
      textColor = Colors.white;
      icon = Icons.cloud_upload;
      statusText = 'Syncing $pendingCount items...';
    } else {
      bgColor = const Color(0xFF48BB78); // green
      textColor = Colors.white;
      icon = Icons.cloud_done;
      statusText = 'All synced';
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: bgColor.withOpacity(0.3),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          _isSyncing
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(textColor),
                  ),
                )
              : Icon(
                  icon,
                  color: textColor,
                  size: 20,
                ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  statusText,
                  style: TextStyle(
                    color: textColor,
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
                if (totalOfflineItems > 0) ...[
                  const SizedBox(height: 2),
                  Text(
                    _buildOfflineItemsText(
                        offlineProjects, offlineTickets, offlineComments),
                    style: TextStyle(
                      color: textColor.withOpacity(0.8),
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if ((!_isOnline || pendingCount > 0) && !_isSyncing)
            TextButton(
              onPressed: _triggerManualSync,
              style: TextButton.styleFrom(
                foregroundColor: textColor,
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                'Sync',
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _buildOfflineItemsText(int projects, int tickets, int comments) {
    final items = <String>[];
    if (projects > 0) items.add('$projects project${projects > 1 ? 's' : ''}');
    if (tickets > 0) items.add('$tickets ticket${tickets > 1 ? 's' : ''}');
    if (comments > 0) items.add('$comments comment${comments > 1 ? 's' : ''}');

    if (items.isEmpty) return '';
    if (items.length == 1) return items.first;
    if (items.length == 2) return '${items[0]} & ${items[1]}';
    return '${items.take(items.length - 1).join(', ')} & ${items.last}';
  }
}

// Compact version for use in app bars or smaller spaces
class CompactSyncStatusWidget extends StatefulWidget {
  final String token;

  const CompactSyncStatusWidget({super.key, required this.token});

  @override
  State<CompactSyncStatusWidget> createState() =>
      _CompactSyncStatusWidgetState();
}

class _CompactSyncStatusWidgetState extends State<CompactSyncStatusWidget> {
  final _syncService = SyncService.instance;
  Map<String, int>? _syncStatus;
  bool _isOnline = true;

  @override
  void initState() {
    super.initState();
    _loadSyncStatus();

    // Refresh every 30 seconds
    _startPeriodicRefresh();
  }

  void _startPeriodicRefresh() {
    Future.delayed(const Duration(seconds: 30), () {
      if (mounted) {
        _loadSyncStatus();
        _startPeriodicRefresh();
      }
    });
  }

  Future<void> _loadSyncStatus() async {
    try {
      final stats = await _syncService.getSyncStats();
      final online = await _syncService.isOnline();
      if (mounted) {
        setState(() {
          _syncStatus = {
            'pending_operations': stats['total'] ?? 0,
          };
          _isOnline = online;
        });
      }
    } catch (e) {
      debugPrint('Failed to load compact sync status: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_syncStatus == null) return const SizedBox.shrink();

    final pendingCount = _syncStatus!['pending_operations'] ?? 0;

    if (pendingCount == 0 && _isOnline) {
      return const SizedBox.shrink();
    }

    IconData icon;
    Color color;

    if (!_isOnline) {
      icon = Icons.cloud_off;
      color = const Color(0xFFED8936);
    } else if (pendingCount > 0) {
      icon = Icons.cloud_upload;
      color = const Color(0xFF4299E1);
    } else {
      icon = Icons.cloud_done;
      color = const Color(0xFF48BB78);
    }

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          if (pendingCount > 0) ...[
            const SizedBox(width: 4),
            Text(
              '$pendingCount',
              style: TextStyle(
                color: color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
