import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:upm/models/notification_item.dart';
import 'package:upm/screens/ticket_detail_page.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/theme/app_theme.dart';

class InboxScreen extends StatefulWidget {
  final String token;

  const InboxScreen({super.key, required this.token});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  final _api = ApiService();

  List<NotificationItem> _items = [];
  bool _isLoading = true;
  bool _isRefreshing = false;
  bool _unreadOnly = false;
  bool _markingAll = false;
  String? _error;
  int _unreadCount = 0;

  @override
  void initState() {
    super.initState();
    _loadInbox();
  }

  Future<void> _loadInbox({bool refresh = false}) async {
    if (!mounted) return;

    setState(() {
      if (refresh) {
        _isRefreshing = true;
      } else {
        _isLoading = true;
      }
      _error = null;
    });

    try {
      final response = await _api.getNotifications(
        perPage: 30,
        unreadOnly: _unreadOnly,
      );
      final rawItems = (response['data'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => NotificationItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      final meta = response['meta'] is Map<String, dynamic>
          ? response['meta'] as Map<String, dynamic>
          : response['meta'] is Map
              ? Map<String, dynamic>.from(response['meta'] as Map)
              : const <String, dynamic>{};

      if (!mounted) return;
      setState(() {
        _items = rawItems;
        _unreadCount = _asInt(meta['unread_count']) ?? 0;
        _isLoading = false;
        _isRefreshing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceAll('Exception: ', '');
        _isLoading = false;
        _isRefreshing = false;
      });
    }
  }

  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }

  Future<void> _markAsRead(NotificationItem item) async {
    if (item.isRead || item.source != 'notification') return;

    final index = _items.indexWhere((e) => e.id == item.id);
    if (index < 0) return;
    final updatedItem = item.copyWith(
      isRead: true,
      readAt: DateTime.now(),
    );
    final wasUnreadOnly = _unreadOnly;

    setState(() {
      if (wasUnreadOnly) {
        _items.removeAt(index);
      } else {
        _items[index] = updatedItem;
      }
      _unreadCount = (_unreadCount - 1).clamp(0, 9999);
    });

    try {
      await _api.markNotificationAsRead(item.id);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (wasUnreadOnly) {
          _items.insert(index, item);
        } else if (index < _items.length) {
          _items[index] = item;
        } else {
          _items.add(item);
        }
        _unreadCount += 1;
      });
    }
  }

  Future<void> _markAllAsRead() async {
    if (_markingAll || _unreadCount == 0) return;

    setState(() => _markingAll = true);

    try {
      await _api.markAllNotificationsAsRead();
      if (!mounted) return;
      setState(() {
        _items = _unreadOnly
            ? []
            : _items
                .map(
                  (item) => item.copyWith(
                    isRead: true,
                    readAt: item.readAt ?? DateTime.now(),
                  ),
                )
                .toList(growable: false);
        _unreadCount = 0;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Semua notifikasi sudah ditandai dibaca'),
          backgroundColor: Color(0xFF48BB78),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal update inbox: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _markingAll = false);
      }
    }
  }

  Future<void> _openItem(NotificationItem item) async {
    await _markAsRead(item);

    final ticketServerId = item.ticketServerId;
    if (ticketServerId != null) {
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TicketDetailPage(
            ticketId: ticketServerId,
            serverTicketId: ticketServerId,
            ticketTitle: item.subjectName ?? item.title,
            token: widget.token,
          ),
        ),
      );
      return;
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          item.subjectType == 'sub-ticket'
              ? 'Detail sub-ticket belum tersedia di versi mobile'
              : 'Item ini belum punya halaman detail di mobile',
        ),
        backgroundColor: AppColors.light.surface,
      ),
    );
  }

  Color _kindColor(NotificationItem item) {
    switch (item.kind) {
      case 'comment':
        return const Color(0xFF4299E1);
      case 'status':
        return const Color(0xFF48BB78);
      case 'assignment':
        return const Color(0xFFED8936);
      case 'deadline':
        return const Color(0xFFF56565);
      case 'created':
        return const Color(0xFF9F7AEA);
      case 'checklist':
        return const Color(0xFF38B2AC);
      default:
        return AppColors.light.textMuted;
    }
  }

  IconData _kindIcon(NotificationItem item) {
    switch (item.kind) {
      case 'comment':
        return Icons.chat_bubble_outline_rounded;
      case 'status':
        return Icons.flag_outlined;
      case 'assignment':
        return Icons.person_add_alt_1_rounded;
      case 'deadline':
        return Icons.alarm_rounded;
      case 'created':
        return Icons.add_task_rounded;
      case 'checklist':
        return Icons.checklist_rounded;
      default:
        return Icons.notifications_none_rounded;
    }
  }

  String _relativeText(NotificationItem item) {
    if (item.createdAtHuman != null && item.createdAtHuman!.trim().isNotEmpty) {
      return item.createdAtHuman!;
    }
    final dt = item.activityAt ?? item.createdAt;
    if (dt == null) return '';

    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Baru saja';
    if (diff.inHours < 1) return '${diff.inMinutes} menit lalu';
    if (diff.inDays < 1) return '${diff.inHours} jam lalu';
    if (diff.inDays < 7) return '${diff.inDays} hari lalu';
    final weeks = (diff.inDays / 7).floor();
    if (weeks < 5) return '$weeks minggu lalu';
    final months = (diff.inDays / 30).floor();
    if (months < 12) return '$months bulan lalu';
    final years = (diff.inDays / 365).floor();
    return '$years tahun lalu';
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Color(0xFFF7FAFC),
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ));

    return Scaffold(
      backgroundColor: AppColors.light.background,
      appBar: AppBar(
        backgroundColor: AppColors.light.background,
        foregroundColor: AppColors.light.textPrimary,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Inbox',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            Text(
              _unreadCount > 0
                  ? '$_unreadCount belum dibaca'
                  : 'Semua update sudah terbaca',
              style: TextStyle(
                color: AppColors.light.textSecondary,
                fontSize: 12,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed:
                (_unreadCount == 0 || _markingAll) ? null : _markAllAsRead,
            child: _markingAll
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.light.info,
                    ),
                  )
                : Text(
                    'Read all',
                    style: TextStyle(
                      color: _unreadCount == 0
                          ? AppColors.light.textMuted
                          : AppColors.light.info,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadInbox(refresh: true),
        color: AppColors.light.info,
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _buildSummaryCard(),
          const SizedBox(height: 16),
          ...List.generate(5, (_) => _buildSkeletonCard()),
        ],
      );
    }

    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          _buildSummaryCard(),
          const SizedBox(height: 24),
          _buildErrorCard(),
        ],
      );
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        _buildSummaryCard(),
        const SizedBox(height: 16),
        if (_items.isEmpty) _buildEmptyCard() else ..._buildNotificationList(),
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _buildSummaryCard() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.light.info.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.notifications_active_outlined,
                  color: AppColors.light.info,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Update untuk kamu',
                      style: TextStyle(
                        color: AppColors.light.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Komentar, assignment, deadline, dan aktivitas terbaru ticket.',
                      style: TextStyle(
                        color: AppColors.light.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildFilterPill(
                  label: 'All',
                  value: _items.length,
                  isActive: !_unreadOnly,
                  onTap: () {
                    if (_unreadOnly) {
                      setState(() => _unreadOnly = false);
                      _loadInbox();
                    }
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildFilterPill(
                  label: 'Unread',
                  value: _unreadCount,
                  isActive: _unreadOnly,
                  onTap: () {
                    if (!_unreadOnly) {
                      setState(() => _unreadOnly = true);
                      _loadInbox();
                    }
                  },
                ),
              ),
            ],
          ),
          if (_isRefreshing) ...[
            const SizedBox(height: 12),
            LinearProgressIndicator(
              minHeight: 3,
              backgroundColor: AppColors.light.surfaceAlt,
              valueColor: AlwaysStoppedAnimation<Color>(AppColors.light.info),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterPill({
    required String label,
    required int value,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isActive ? AppColors.light.info : AppColors.light.surfaceAlt,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isActive
                ? AppColors.light.info
                : AppColors.light.textMuted.withValues(alpha: 0.25),
          ),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: isActive ? Colors.white : AppColors.light.textPrimary,
                fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: isActive
                    ? Colors.white.withValues(alpha: 0.22)
                    : AppColors.light.textMuted.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$value',
                style: TextStyle(
                  color: isActive ? Colors.white : AppColors.light.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildNotificationList() {
    return [
      for (final item in _items) ...[
        _buildNotificationCard(item),
        const SizedBox(height: 10),
      ],
    ];
  }

  Widget _buildNotificationCard(NotificationItem item) {
    final accent = _kindColor(item);
    final unread = !item.isRead;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _openItem(item),
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: unread ? AppColors.light.surface : AppColors.light.surfaceAlt,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: unread
                  ? accent.withValues(alpha: 0.45)
                  : AppColors.light.textMuted.withValues(alpha: 0.15),
            ),
            boxShadow: unread
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.12),
                      blurRadius: 16,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(_kindIcon(item), color: accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            item.title,
                            style: TextStyle(
                              color: AppColors.light.textPrimary,
                              fontSize: 15,
                              fontWeight:
                                  unread ? FontWeight.w700 : FontWeight.w600,
                            ),
                          ),
                        ),
                        if (unread)
                          Container(
                            width: 10,
                            height: 10,
                            margin: const EdgeInsets.only(left: 8, top: 4),
                            decoration: BoxDecoration(
                              color: AppColors.light.info,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                    if (item.body.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        item.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppColors.light.textSecondary,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildMetaChip(
                          icon: Icons.schedule_rounded,
                          text: _relativeText(item),
                        ),
                        if (item.projectName != null &&
                            item.projectName!.isNotEmpty)
                          _buildMetaChip(
                            icon: Icons.folder_open_rounded,
                            text: item.projectName!,
                          ),
                        if (item.subjectCode != null &&
                            item.subjectCode!.isNotEmpty)
                          _buildMetaChip(
                            icon: Icons.confirmation_number_outlined,
                            text: item.subjectCode!,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          item.actionLabel ??
                              (item.canOpenTicket
                                  ? 'Lihat detail'
                                  : 'Lihat update'),
                          style: TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.arrow_forward_rounded,
                          size: 16,
                          color: accent,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetaChip({required IconData icon, required String text}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.light.surfaceAlt,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: AppColors.light.textMuted),
          const SizedBox(width: 6),
          Text(
            text,
            style: TextStyle(
              color: AppColors.light.textMuted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(
            Icons.mark_email_read_outlined,
            size: 52,
            color: AppColors.light.textMuted,
          ),
          const SizedBox(height: 16),
          Text(
            'Inbox kosong',
            style: TextStyle(
              color: AppColors.light.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Belum ada update baru untuk ditampilkan. Tarik ke bawah untuk cek lagi.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.light.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorCard() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        children: [
          Icon(
            Icons.cloud_off_rounded,
            size: 52,
            color: AppColors.light.danger,
          ),
          const SizedBox(height: 16),
          Text(
            'Inbox gagal dimuat',
            style: TextStyle(
              color: AppColors.light.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _error ?? 'Terjadi kesalahan saat mengambil inbox.',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: AppColors.light.textSecondary,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          ElevatedButton.icon(
            onPressed: _loadInbox,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Coba lagi'),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.light.info,
              foregroundColor: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSkeletonCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.light.surfaceAlt,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: AppColors.light.textMuted.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: double.infinity,
                  height: 14,
                  decoration: BoxDecoration(
                    color: AppColors.light.textMuted.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: 180,
                  height: 12,
                  decoration: BoxDecoration(
                    color: AppColors.light.textMuted.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Container(
                      width: 90,
                      height: 24,
                      decoration: BoxDecoration(
                        color: AppColors.light.textMuted.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 70,
                      height: 24,
                      decoration: BoxDecoration(
                        color: AppColors.light.textMuted.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
