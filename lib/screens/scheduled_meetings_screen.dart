import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:upm/models/meeting_location_model.dart';
import 'package:upm/models/scheduled_meeting_model.dart';
import 'package:upm/screens/scheduled_meeting_detail_screen.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/theme/app_theme.dart';
import 'package:upm/widgets/scheduled_meeting_form_sheet.dart';

class ScheduledMeetingsScreen extends StatefulWidget {
  const ScheduledMeetingsScreen({super.key});

  @override
  State<ScheduledMeetingsScreen> createState() =>
      _ScheduledMeetingsScreenState();
}

class _ScheduledMeetingsScreenState extends State<ScheduledMeetingsScreen> {
  final _api = ApiService();
  static const _pageBg = Color(0xFFF7FAFC);
  static const _appBarBg = Color(0xFFF7FAFC);
  static const _panelBg = Colors.white;
  static const _panelBorder = Color(0xFFE2E8F0);
  static const _mutedText = Color(0xFF718096);
  static const _softText = Color(0xFF4A5568);
  static const _primaryBlue = Color(0xFF2563EB);
  static const _roseBorder = Color(0xFFD9A5A5);
  static const _emerald = Color(0xFF10B981);
  static const _cyan = Color(0xFF0EA5E9);

  List<ScheduledMeeting> _meetings = [];
  List<MeetingLocation> _meetingLocations = [];
  bool _isLoading = true;
  String _selectedView = 'active';
  bool _showInactiveSchedules = false;
  int _leadDays = 3;
  String? _error;
  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime.now();
  bool _staticDataLoaded = false;
  int _requestVersion = 0;
  Timer? _reloadDebounce;
  int? _disablingMeetingId;

  static const _viewLabels = <String, String>{
    'active': 'Aktif',
    'ongoing': 'On Going',
    'history': 'Histori',
    'calendar': 'Kalender',
  };

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _reloadDebounce?.cancel();
    super.dispose();
  }

  Future<void> _loadAll() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      await _loadMeetings(showLoader: false);
      if (!mounted) return;
      setState(() => _isLoading = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceAll('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }

  Future<void> _loadStaticDataIfNeeded({bool force = false}) async {
    if (_staticDataLoaded && !force) return;

    final results = await Future.wait([
      _api.getMeetingLocations(),
      _api.getGeneralSettings(),
    ]);

    final locations = (results[0] as List<Map<String, dynamic>>)
        .map(MeetingLocation.fromJson)
        .toList(growable: false);
    final settings = results[1] as Map<String, dynamic>;

    if (!mounted) return;
    setState(() {
      _meetingLocations = locations;
      _leadDays = _asInt(settings['scheduledMeetingLeadDays']) ?? 3;
      _staticDataLoaded = true;
    });
  }

  Future<void> _loadMeetings({bool showLoader = true}) async {
    final version = ++_requestVersion;

    if (showLoader && mounted) {
      setState(() => _error = null);
    }

    try {
      final query = _buildMeetingQuery();
      final meetingsRaw = <Map<String, dynamic>>[];

      Future<List<Map<String, dynamic>>> fetchMeetings({
        required String scope,
        required String status,
        DateTime? dateFrom,
        DateTime? dateTo,
      }) {
        return _api.getScheduledMeetings(
          scope: scope,
          status: status,
          dateFrom: dateFrom,
          dateTo: dateTo,
        );
      }

      if (_selectedView == 'history') {
        final results = await Future.wait([
          fetchMeetings(scope: 'current', status: 'active'),
          fetchMeetings(scope: 'history', status: 'all'),
        ]);
        meetingsRaw.addAll(results[0]);
        meetingsRaw.addAll(results[1]);
      } else {
        meetingsRaw.addAll(await fetchMeetings(
          scope: query.scope,
          status: query.status,
          dateFrom: query.dateFrom,
          dateTo: query.dateTo,
        ));
      }

      if (!mounted || version != _requestVersion) return;

      setState(() {
        _meetings =
            meetingsRaw.map(ScheduledMeeting.fromJson).toList(growable: false);
        _error = null;
      });
    } catch (e) {
      if (!mounted || version != _requestVersion) return;
      setState(() {
        final message = e.toString().replaceAll('Exception: ', '');
        _error = message.contains('429')
            ? 'Terlalu banyak request ke server. Tunggu sekitar 1 menit lalu coba lagi.'
            : message;
      });
    }
  }

  ({String scope, String status, DateTime? dateFrom, DateTime? dateTo})
      _buildMeetingQuery() {
    switch (_selectedView) {
      case 'ongoing':
        return (
          scope: 'current',
          status: 'active',
          dateFrom: null,
          dateTo: null,
        );
      case 'history':
        return (
          scope: 'history',
          status: 'all',
          dateFrom: null,
          dateTo: null,
        );
      case 'calendar':
        return (
          scope: 'calendar',
          status: 'active',
          dateFrom: _calendarStart(_focusedDay),
          dateTo: _calendarEnd(_focusedDay),
        );
      case 'active':
      default:
        return (
          scope: 'all',
          status: _showInactiveSchedules ? 'inactive' : 'active',
          dateFrom: null,
          dateTo: null,
        );
    }
  }

  void _scheduleReload({Duration delay = const Duration(milliseconds: 250)}) {
    _reloadDebounce?.cancel();
    _reloadDebounce = Timer(delay, () {
      _loadMeetings();
    });
  }

  DateTime _dayOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  DateTime _calendarStart(DateTime date) {
    final first = DateTime(date.year, date.month, 1);
    return first.subtract(Duration(days: first.weekday % 7));
  }

  DateTime _calendarEnd(DateTime date) {
    final last = DateTime(date.year, date.month + 1, 0);
    return last.add(Duration(days: 6 - (last.weekday % 7)));
  }

  bool _isMeetingCompleted(ScheduledMeeting meeting) {
    if (meeting.attendanceRecorded) return true;
    if ((meeting.result ?? '').trim().isNotEmpty) return true;
    return meeting.resultItems.any((item) => item.point.trim().isNotEmpty);
  }

  bool _isMeetingToday(ScheduledMeeting meeting) {
    return _dayOnly(meeting.occurrenceDate) == _dayOnly(DateTime.now());
  }

  bool _isMeetingPast(ScheduledMeeting meeting) {
    return _dayOnly(meeting.occurrenceDate).isBefore(_dayOnly(DateTime.now()));
  }

  bool _isMeetingMissed(ScheduledMeeting meeting) {
    return _isMeetingPast(meeting) && !_isMeetingCompleted(meeting);
  }

  int _compareMeetingsByTitle(ScheduledMeeting a, ScheduledMeeting b) {
    final titleCompare = a.title.toLowerCase().compareTo(b.title.toLowerCase());
    if (titleCompare != 0) return titleCompare;

    final dateCompare = a.meetingDate.compareTo(b.meetingDate);
    if (dateCompare != 0) return dateCompare;

    return (a.meetingTime ?? '').compareTo(b.meetingTime ?? '');
  }

  int _compareMeetingsByDateDesc(ScheduledMeeting a, ScheduledMeeting b) {
    final dateCompare = b.occurrenceDate.compareTo(a.occurrenceDate);
    if (dateCompare != 0) return dateCompare;

    final timeCompare = (b.meetingTime ?? '').compareTo(a.meetingTime ?? '');
    if (timeCompare != 0) return timeCompare;

    return a.title.toLowerCase().compareTo(b.title.toLowerCase());
  }

  List<ScheduledMeeting> get _visibleMeetings {
    switch (_selectedView) {
      case 'active':
        final grouped = <int, List<ScheduledMeeting>>{};
        for (final meeting in _meetings) {
          grouped.putIfAbsent(meeting.id, () => []).add(meeting);
        }

        final templates = grouped.values
            .map((group) {
              final sorted = [...group]
                ..sort((a, b) => a.meetingDate.compareTo(b.meetingDate));

              if (_showInactiveSchedules) {
                return sorted.firstWhere(
                  (meeting) => !_isMeetingCompleted(meeting),
                  orElse: () => sorted.first,
                );
              }

              for (final meeting in sorted) {
                if (!_isMeetingCompleted(meeting) &&
                    !_isMeetingMissed(meeting)) {
                  return meeting;
                }
              }
              return null;
            })
            .whereType<ScheduledMeeting>()
            .toList()
          ..sort(_compareMeetingsByTitle);

        return templates;
      case 'ongoing':
        final meetings = _meetings
            .where((meeting) => !_isMeetingCompleted(meeting))
            .where(_isMeetingToday)
            .toList()
          ..sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
        return meetings;
      case 'history':
        final seen = <String>{};
        final deduped = _meetings.where((meeting) {
          if (seen.contains(meeting.occurrenceKey)) {
            return false;
          }
          seen.add(meeting.occurrenceKey);
          return true;
        }).toList();

        final missed = deduped
            .where((meeting) => !_isMeetingCompleted(meeting))
            .where(_isMeetingPast)
            .toList()
          ..sort(_compareMeetingsByDateDesc);
        final completed = deduped.where(_isMeetingCompleted).toList()
          ..sort(_compareMeetingsByDateDesc);
        return [...missed, ...completed];
      case 'calendar':
      default:
        return _meetings;
    }
  }

  List<ScheduledMeeting> _meetingsForDay(DateTime day) {
    final target = _dayOnly(day);
    return _visibleMeetings
        .where((meeting) => _dayOnly(meeting.occurrenceDate) == target)
        .toList()
      ..sort((a, b) => a.startDateTime.compareTo(b.startDateTime));
  }

  Map<DateTime, List<ScheduledMeeting>> get _eventMap {
    final map = <DateTime, List<ScheduledMeeting>>{};
    for (final meeting in _visibleMeetings) {
      final key = _dayOnly(meeting.occurrenceDate);
      map.putIfAbsent(key, () => []).add(meeting);
    }
    return map;
  }

  Future<void> _openCreateMeeting() async {
    try {
      await _loadStaticDataIfNeeded();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal memuat data form meeting: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
      return;
    }
    if (!mounted) return;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ScheduledMeetingFormSheet(
        meetingLocations: _meetingLocations,
        onSave: (meeting) async {
          await _api.createScheduledMeeting(meeting.toCreatePayload());
        },
      ),
    );

    if (saved == true) {
      await _loadAll();
    }
  }

  Future<void> _openDetail(ScheduledMeeting meeting) async {
    final result = await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ScheduledMeetingDetailScreen(initialMeeting: meeting),
      ),
    );

    if (result == true || result == null) {
      await _loadAll();
    }
  }

  Future<void> _generateMeetings() async {
    try {
      await _loadStaticDataIfNeeded();
    } catch (_) {
      // Keep using the current fallback lead-days value if settings fail.
    }
    if (!mounted) return;

    final controller = TextEditingController(text: '$_leadDays');
    final value = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.light.surface,
        title: Text(
          'Generate Occurrence',
          style: TextStyle(color: AppColors.light.textPrimary),
        ),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          style: TextStyle(color: AppColors.light.textPrimary),
          decoration: InputDecoration(
            labelText: 'Hari ke depan',
            labelStyle: TextStyle(color: AppColors.light.textMuted),
            filled: true,
            fillColor: AppColors.light.surfaceAlt,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(
              context,
              int.tryParse(controller.text.trim()),
            ),
            child: const Text('Generate'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null) return;

    try {
      final response = await _api.generateScheduledMeetings(days: value);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            response['message']?.toString() ??
                'Generate scheduled meeting selesai',
          ),
          backgroundColor: const Color(0xFF48BB78),
        ),
      );
      await _loadAll();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal generate: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    }
  }

  Color _modeColor(ScheduledMeeting meeting) {
    return meeting.isOnline ? const Color(0xFF0EA5E9) : const Color(0xFF10B981);
  }

  BoxDecoration _panelDecoration({
    Color color = _panelBg,
    Color borderColor = _panelBorder,
    double radius = 18,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor.withValues(alpha: 0.7)),
    );
  }

  bool get _isCalendarView => _selectedView == 'calendar';
  bool get _isActiveListView => _selectedView == 'active';

  String get _viewTitle {
    switch (_selectedView) {
      case 'ongoing':
        return 'Meeting hari ini';
      case 'history':
        return 'Riwayat dan hasil meeting';
      case 'calendar':
        return 'Kalender meeting';
      case 'active':
      default:
        return _showInactiveSchedules ? 'Schedule nonaktif' : 'Schedule aktif';
    }
  }

  String get _viewSubtitle {
    switch (_selectedView) {
      case 'ongoing':
        return 'Fokus ke meeting yang perlu dijalankan hari ini.';
      case 'history':
        return 'Lihat meeting yang terlewat dan yang sudah dicatat hasilnya.';
      case 'calendar':
        return 'Pantau distribusi meeting dalam tampilan kalender.';
      case 'active':
      default:
        return _showInactiveSchedules
            ? 'Daftar template meeting yang sudah dinonaktifkan.'
            : 'Template meeting yang masih berjalan dan siap dieksekusi.';
    }
  }

  int get _currentViewCount {
    if (_selectedView == 'calendar') {
      return _meetingsForDay(_selectedDay).length;
    }
    return _visibleMeetings.length;
  }

  Future<void> _disableMeeting(ScheduledMeeting meeting) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.light.surface,
        title: Text(
          'Nonaktifkan Meeting',
          style: TextStyle(color: AppColors.light.textPrimary),
        ),
        content: Text(
          'Meeting "${meeting.title}" akan dipindahkan ke daftar nonaktif.',
          style: TextStyle(color: AppColors.light.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF56565),
              foregroundColor: Colors.white,
            ),
            child: const Text('Disable'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _disablingMeetingId = meeting.id);
    try {
      await _api.deleteScheduledMeeting(meeting.id);
      await _loadMeetings(showLoader: false);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Meeting berhasil dinonaktifkan'),
          backgroundColor: Color(0xFF48BB78),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal disable meeting: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    } finally {
      if (mounted) setState(() => _disablingMeetingId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _pageBg,
      appBar: AppBar(
        backgroundColor: _appBarBg,
        foregroundColor: AppColors.light.textPrimary,
        title: const Text('Scheduled Meetings'),
        actions: [
          IconButton(
            tooltip: 'Generate occurrences',
            onPressed: _generateMeetings,
            icon: const Icon(Icons.auto_awesome_outlined),
          ),
          IconButton(
            tooltip: 'Tambah meeting',
            onPressed: _openCreateMeeting,
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildErrorState()
              : RefreshIndicator(
                  onRefresh: _loadAll,
                  color: const Color(0xFF2563EB),
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      _buildFilters(),
                      const SizedBox(height: 12),
                      if (_isCalendarView)
                        _buildCalendarView()
                      else
                        _buildListView(),
                      const SizedBox(height: 24),
                    ],
                  ),
                ),
    );
  }

  Widget _buildFilters() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: _panelDecoration(
        color: AppColors.light.surfaceAlt,
        borderColor: const Color(0xFFE2E8F0),
        radius: 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tampilan',
            style: TextStyle(
              color: AppColors.light.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            _viewSubtitle,
            style: TextStyle(color: _mutedText, height: 1.35),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: _viewLabels.entries.map((entry) {
                final active = _selectedView == entry.key;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () {
                        setState(() {
                          _selectedView = entry.key;
                          if (_selectedView != 'active') {
                            _showInactiveSchedules = false;
                          }
                        });
                        _scheduleReload();
                      },
                      child: Ink(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: active ? _primaryBlue : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: active
                                ? _primaryBlue
                                : _roseBorder.withValues(alpha: 0.9),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (active) ...[
                              const Icon(
                                Icons.check,
                                size: 14,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 6),
                            ],
                            Text(
                              entry.value,
                              style: TextStyle(
                                color: active
                                    ? Colors.white
                                    : AppColors.light.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ),
          if (_isActiveListView) ...[
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () {
                setState(
                    () => _showInactiveSchedules = !_showInactiveSchedules);
                _scheduleReload();
              },
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: _panelDecoration(
                  color: AppColors.light.surfaceAlt,
                  borderColor: _showInactiveSchedules
                      ? _primaryBlue
                      : const Color(0xFFE2E8F0),
                  radius: 12,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showInactiveSchedules
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: AppColors.light.textPrimary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _showInactiveSchedules
                          ? 'Menampilkan schedule nonaktif'
                          : 'Tap untuk lihat schedule nonaktif',
                      style: TextStyle(
                        color: AppColors.light.textPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildListView() {
    final meetings = _visibleMeetings;

    if (meetings.isEmpty) {
      return _buildEmptyState();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: _viewTitle,
          subtitle: '$_currentViewCount item ditampilkan',
          icon: _selectedView == 'history'
              ? Icons.history_rounded
              : _selectedView == 'ongoing'
                  ? Icons.bolt_rounded
                  : Icons.view_stream_rounded,
        ),
        const SizedBox(height: 10),
        ...meetings.map(_buildMeetingCard),
      ],
    );
  }

  Widget _buildSectionHeader({
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: AppColors.light.textPrimary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: AppColors.light.textPrimary, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.light.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: _mutedText,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildMeetingCard(ScheduledMeeting meeting) {
    final color = _modeColor(meeting);
    final dateLabel = DateFormat('EEE, dd MMM').format(meeting.occurrenceDate);
    final statusTone = meeting.attendanceRecorded
        ? const Color(0xFF93C5FD)
        : meeting.isOnline
            ? _cyan
            : _emerald;
    final surface =
        meeting.attendanceRecorded ? const Color(0xFFEBF8FF) : _panelBg;
    return GestureDetector(
      onTap: () => _openDetail(meeting),
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(1),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: LinearGradient(
            colors: [
              color.withValues(alpha: 0.55),
              Colors.white.withValues(alpha: 0.08),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x18000000),
              blurRadius: 14,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: _panelDecoration(
            color: surface,
            borderColor: color.withValues(alpha: 0.45),
            radius: 19,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            meeting.isOnline
                                ? 'Online meeting'
                                : 'Offline meeting',
                            style: TextStyle(
                              color: color,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          meeting.title,
                          style: TextStyle(
                            color: AppColors.light.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.1,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '$dateLabel • ${meeting.meetingTime ?? '-'}',
                          style: TextStyle(
                            color: _mutedText,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: statusTone.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          meeting.attendanceRecorded
                              ? Icons.fact_check_outlined
                              : Icons.chevron_right_rounded,
                          color: statusTone,
                          size: 18,
                        ),
                      ),
                      if (_isActiveListView &&
                          !_showInactiveSchedules &&
                          meeting.isActive) ...[
                        const SizedBox(height: 10),
                        TextButton(
                          onPressed: _disablingMeetingId == meeting.id
                              ? null
                              : () => _disableMeeting(meeting),
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.light.danger,
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            minimumSize: Size.zero,
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          child: _disablingMeetingId == meeting.id
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFFE53E3E),
                                  ),
                                )
                              : const Text('Disable'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _inlineBadge(dateLabel, const Color(0xFF94A3B8)),
                  _inlineBadge(
                    meeting.meetingTime ?? '-',
                    const Color(0xFF94A3B8),
                  ),
                  _inlineBadge(
                    meeting.attendanceRecorded ? 'Recorded' : 'Open',
                    meeting.attendanceRecorded
                        ? const Color(0xFF93C5FD)
                        : const Color(0xFFF59E0B),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.light.textPrimary.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  meeting.displayLocation,
                  style: const TextStyle(
                    color: _softText,
                    fontSize: 13,
                    height: 1.35,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: AppColors.light.textPrimary.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.people_outline_rounded,
                      size: 18,
                      color: _mutedText,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${meeting.presentCount}/${meeting.participantCount} hadir',
                      style: const TextStyle(
                        color: _mutedText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  Text(
                    meeting.attendanceRecorded
                        ? 'Sudah dicatat'
                        : 'Tap untuk detail',
                    style: const TextStyle(
                      color: _mutedText,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _inlineBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        border: Border.all(color: color.withValues(alpha: 0.22)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildCalendarHeader(int selectedCount) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionHeader(
          title: _viewTitle,
          subtitle: 'Pilih tanggal untuk melihat agenda meeting harian',
          icon: Icons.calendar_month_rounded,
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.light.textPrimary.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: _primaryBlue.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.today_rounded,
                  color: _primaryBlue,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DateFormat('EEEE, dd MMMM yyyy').format(_selectedDay),
                      style: TextStyle(
                        color: AppColors.light.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$selectedCount meeting terjadwal pada tanggal ini',
                      style: const TextStyle(
                        color: _mutedText,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: AppColors.light.textPrimary.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$selectedCount agenda',
                  style: TextStyle(
                    color: AppColors.light.textPrimary,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCalendarView() {
    final selectedMeetings = _meetingsForDay(_selectedDay);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCalendarHeader(selectedMeetings.length),
          const SizedBox(height: 14),
          TableCalendar<ScheduledMeeting>(
            firstDay: DateTime.utc(2024, 1, 1),
            lastDay: DateTime.utc(2040, 12, 31),
            focusedDay: _focusedDay,
            selectedDayPredicate: (day) => isSameDay(day, _selectedDay),
            calendarFormat: CalendarFormat.month,
            startingDayOfWeek: StartingDayOfWeek.sunday,
            eventLoader: (day) => _eventMap[_dayOnly(day)] ?? const [],
            headerStyle: const HeaderStyle(
              formatButtonVisible: false,
              titleCentered: true,
              titleTextStyle: TextStyle(
                color: Color(0xFF1A202C),
                fontWeight: FontWeight.w700,
                fontSize: 16,
              ),
              leftChevronIcon: Icon(Icons.chevron_left, color: Color(0xFF1A202C)),
              rightChevronIcon: Icon(Icons.chevron_right, color: Color(0xFF1A202C)),
            ),
            daysOfWeekStyle: const DaysOfWeekStyle(
              weekdayStyle: TextStyle(color: _mutedText),
              weekendStyle: TextStyle(color: _mutedText),
            ),
            calendarStyle: CalendarStyle(
              defaultTextStyle: TextStyle(color: AppColors.light.textPrimary),
              weekendTextStyle: TextStyle(color: AppColors.light.textPrimary),
              outsideTextStyle: const TextStyle(color: Color(0xFF64748B)),
              todayDecoration: BoxDecoration(
                color: const Color(0xFF0EA5E9).withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              selectedDecoration: const BoxDecoration(
                color: Color(0xFF2563EB),
                shape: BoxShape.circle,
              ),
              markerDecoration: const BoxDecoration(
                color: Color(0xFFF59E0B),
                shape: BoxShape.circle,
              ),
            ),
            calendarBuilders: CalendarBuilders(
              markerBuilder: (context, day, events) {
                if (events.isEmpty) return const SizedBox.shrink();
                return Positioned(
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: events.length >= 3
                          ? const Color(0xFFF59E0B)
                          : const Color(0xFF0F172A),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${events.length}',
                      style: const TextStyle(
                        color: Color(0xFFF8FAFC),
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                );
              },
            ),
            onDaySelected: (selectedDay, focusedDay) {
              setState(() {
                _selectedDay = _dayOnly(selectedDay);
                _focusedDay = focusedDay;
              });
            },
            onPageChanged: (focusedDay) {
              setState(() => _focusedDay = focusedDay);
              _scheduleReload(delay: const Duration(milliseconds: 150));
            },
          ),
          const SizedBox(height: 14),
          if (selectedMeetings.isEmpty)
            const Text(
              'Tidak ada meeting di tanggal ini',
              style: TextStyle(color: _mutedText),
            )
          else
            ...selectedMeetings.map(_buildMeetingCard),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.cloud_off, size: 48, color: Color(0xFFF56565)),
            const SizedBox(height: 14),
            Text(
              _error ?? 'Gagal memuat scheduled meeting',
              style: TextStyle(color: AppColors.light.textPrimary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _loadAll,
              icon: const Icon(Icons.refresh),
              label: const Text('Coba lagi'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: _panelDecoration(),
      child: const Column(
        children: [
          Icon(Icons.event_busy_outlined, color: _mutedText, size: 48),
          SizedBox(height: 12),
          Text(
            'Belum ada scheduled meeting',
            style: TextStyle(
              color: Color(0xFF1A202C),
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Tap tombol Meeting untuk membuat schedule baru.',
            style: TextStyle(color: _mutedText),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
