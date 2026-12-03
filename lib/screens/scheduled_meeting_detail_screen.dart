import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:upm/models/meeting_location_model.dart';
import 'package:upm/models/scheduled_meeting_model.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/widgets/scheduled_meeting_attendance_sheet.dart';
import 'package:upm/widgets/scheduled_meeting_form_sheet.dart';

class ScheduledMeetingDetailScreen extends StatefulWidget {
  final ScheduledMeeting initialMeeting;

  const ScheduledMeetingDetailScreen({
    super.key,
    required this.initialMeeting,
  });

  @override
  State<ScheduledMeetingDetailScreen> createState() =>
      _ScheduledMeetingDetailScreenState();
}

class _ScheduledMeetingDetailScreenState
    extends State<ScheduledMeetingDetailScreen> {
  final _api = ApiService();
  late ScheduledMeeting _meeting;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _meeting = widget.initialMeeting;
    _loadDetail();
  }

  Future<void> _loadDetail() async {
    setState(() => _isLoading = true);
    try {
      final json = await _api.getScheduledMeeting(_meeting.id);
      if (!mounted) return;
      setState(() {
        final detailed = ScheduledMeeting.fromJson(json);
        _meeting = detailed.copyWith(
          occurrenceDate: widget.initialMeeting.occurrenceDate,
          occurrenceKey: widget.initialMeeting.occurrenceKey,
          result: widget.initialMeeting.result,
          resultItems: widget.initialMeeting.resultItems.isNotEmpty
              ? widget.initialMeeting.resultItems
              : detailed.resultItems,
          attendanceRecorded: widget.initialMeeting.attendanceRecorded ||
              detailed.attendanceRecorded,
          executedAt: widget.initialMeeting.executedAt ?? detailed.executedAt,
          presentCount: widget.initialMeeting.presentCount > 0
              ? widget.initialMeeting.presentCount
              : detailed.presentCount,
          participants: widget.initialMeeting.participants.isNotEmpty
              ? widget.initialMeeting.participants
              : detailed.participants,
        );
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<void> _openEdit() async {
    List<MeetingLocation> locations = [];
    try {
      final locationMaps = await _api.getMeetingLocations();
      locations = locationMaps
          .map((e) => MeetingLocation.fromJson(e))
          .toList(growable: false);
    } catch (_) {}
    if (!mounted) return;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ScheduledMeetingFormSheet(
        initialMeeting: _meeting,
        meetingLocations: locations,
        onSave: (meeting) async {
          final result = await _api.updateScheduledMeeting(
              _meeting.id, meeting.toCreatePayload());
          _meeting = ScheduledMeeting.fromJson(result).copyWith(
            occurrenceDate: _meeting.occurrenceDate,
            occurrenceKey: _meeting.occurrenceKey,
          );
        },
      ),
    );

    if (saved == true) {
      await _loadDetail();
    }
  }

  Future<void> _openAttendance() async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ScheduledMeetingAttendanceSheet(
        meeting: _meeting,
        onSave: ({
          required List<ScheduledMeetingParticipant> participants,
          required String? resultText,
          required List<ScheduledMeetingResultItem> resultItems,
        }) async {
          final payload = _meeting.toAttendancePayload(
            resultText: resultText,
            items: resultItems,
            attendanceParticipants: participants,
          );
          final result =
              await _api.updateScheduledMeetingAttendance(_meeting.id, payload);
          _meeting = ScheduledMeeting.fromJson(result);
        },
      ),
    );

    if (saved == true) {
      await _loadDetail();
      if (mounted) Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final titleStyle = Theme.of(context).textTheme.titleMedium?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w700,
        );

    return Scaffold(
      backgroundColor: const Color(0xFF1E293B),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        foregroundColor: Colors.white,
        title: const Text('Scheduled Meeting'),
        actions: [
          IconButton(
            onPressed: _openEdit,
            icon: const Icon(Icons.edit_outlined),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFF2563EB),
        foregroundColor: Colors.white,
        onPressed: _openAttendance,
        icon: const Icon(Icons.fact_check_outlined),
        label:
            Text(_meeting.attendanceRecorded ? 'Update Result' : 'Attendance'),
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadDetail,
              color: const Color(0xFF2563EB),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: const Color(0xFF334155),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _badge(
                                _meeting.isOnline ? 'Online' : 'Offline',
                                _meeting.isOnline
                                    ? const Color(0xFF0EA5E9)
                                    : const Color(0xFF10B981)),
                            _badge(
                              _meeting.recurrenceType.toUpperCase(),
                              const Color(0xFF8B5CF6),
                            ),
                            if (_meeting.attendanceRecorded)
                              _badge('Recorded', const Color(0xFF2563EB)),
                            if (!_meeting.isActive)
                              _badge('Inactive', const Color(0xFFF56565)),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _meeting.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 10),
                        _infoRow(
                          Icons.event_outlined,
                          DateFormat('EEEE, dd MMM yyyy')
                              .format(_meeting.occurrenceDate),
                        ),
                        _infoRow(
                          Icons.schedule_outlined,
                          _meeting.meetingTime ?? '-',
                        ),
                        _infoRow(
                          _meeting.isOnline
                              ? Icons.videocam_outlined
                              : Icons.place_outlined,
                          _meeting.displayLocation,
                        ),
                        _infoRow(
                          Icons.people_outline,
                          '${_meeting.presentCount}/${_meeting.participantCount} hadir',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  _sectionCard(
                    title: 'Agenda',
                    child: Text(
                      (_meeting.agenda ?? '').trim().isEmpty
                          ? 'Belum ada agenda'
                          : _meeting.agenda!,
                      style: const TextStyle(
                        color: Color(0xFFE2E8F0),
                        height: 1.45,
                      ),
                    ),
                    titleStyle: titleStyle,
                  ),
                  const SizedBox(height: 12),
                  _sectionCard(
                    title: 'Peserta',
                    titleStyle: titleStyle,
                    child: Column(
                      children: _meeting.participants
                          .map(
                            (participant) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: participant.isPresent
                                      ? const Color(0xFF48BB78)
                                      : const Color(0xFF475569),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          participant.employeeName,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          participant.employeeCompany ??
                                              participant.employeeEmail ??
                                              '-',
                                          style: const TextStyle(
                                            color: Color(0xFFA0AEC0),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    participant.isPresent
                                        ? Icons.check_circle
                                        : Icons.radio_button_unchecked,
                                    color: participant.isPresent
                                        ? const Color(0xFF48BB78)
                                        : const Color(0xFFA0AEC0),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  _sectionCard(
                    title: 'Hasil Meeting',
                    titleStyle: titleStyle,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (_meeting.result ?? '').trim().isEmpty
                              ? 'Belum ada hasil meeting'
                              : _meeting.result!,
                          style: const TextStyle(
                            color: Color(0xFFE2E8F0),
                            height: 1.45,
                          ),
                        ),
                        if (_meeting.resultItems.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          ..._meeting.resultItems.map(
                            (item) => Container(
                              margin: const EdgeInsets.only(bottom: 8),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.point,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    [
                                      if (item.pic != null) 'PIC: ${item.pic}',
                                      if (item.deadline != null)
                                        'Deadline: ${DateFormat('dd MMM yyyy').format(item.deadline!)}',
                                    ].join(' • '),
                                    style: const TextStyle(
                                      color: Color(0xFFA0AEC0),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 100),
                ],
              ),
            ),
    );
  }

  Widget _sectionCard({
    required String title,
    required Widget child,
    TextStyle? titleStyle,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF334155),
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: titleStyle),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w700,
          fontSize: 11,
        ),
      ),
    );
  }

  Widget _infoRow(IconData icon, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: const Color(0xFFA0AEC0)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                color: Color(0xFFE2E8F0),
                fontSize: 14,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
