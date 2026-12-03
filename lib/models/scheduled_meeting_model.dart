class ScheduledMeeting {
  final int id;
  final String occurrenceKey;
  final String title;
  final DateTime meetingDate;
  final DateTime occurrenceDate;
  final DateTime? templateMeetingDate;
  final String? meetingTime;
  final String meetingMode;
  final int? meetingLocationId;
  final String? meetingLocationName;
  final String? onlineUrl;
  final bool repeatWeekly;
  final String recurrenceType;
  final int recurrenceInterval;
  final List<int> recurrenceDaysOfWeek;
  final String recurrenceEndType;
  final DateTime? recurrenceEndDate;
  final int? recurrenceCount;
  final String? agenda;
  final String? result;
  final List<ScheduledMeetingResultItem> resultItems;
  final String? location;
  final bool isActive;
  final DateTime? executedAt;
  final bool attendanceRecorded;
  final String? weekLabel;
  final int? createdBy;
  final String? createdByName;
  final int? updatedBy;
  final String? updatedByName;
  final List<ScheduledMeetingParticipant> participants;
  final int participantCount;
  final int presentCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ScheduledMeeting({
    required this.id,
    required this.occurrenceKey,
    required this.title,
    required this.meetingDate,
    required this.occurrenceDate,
    this.templateMeetingDate,
    this.meetingTime,
    required this.meetingMode,
    this.meetingLocationId,
    this.meetingLocationName,
    this.onlineUrl,
    required this.repeatWeekly,
    required this.recurrenceType,
    required this.recurrenceInterval,
    required this.recurrenceDaysOfWeek,
    required this.recurrenceEndType,
    this.recurrenceEndDate,
    this.recurrenceCount,
    this.agenda,
    this.result,
    required this.resultItems,
    this.location,
    required this.isActive,
    this.executedAt,
    required this.attendanceRecorded,
    this.weekLabel,
    this.createdBy,
    this.createdByName,
    this.updatedBy,
    this.updatedByName,
    required this.participants,
    required this.participantCount,
    required this.presentCount,
    this.createdAt,
    this.updatedAt,
  });

  factory ScheduledMeeting.fromJson(Map<String, dynamic> json) {
    final meetingDate = _parseDateOnly(json['meeting_date']) ?? DateTime.now();
    final occurrenceDate =
        _parseDateOnly(json['occurrence_date']) ?? meetingDate;

    return ScheduledMeeting(
      id: _asInt(json['id']) ?? 0,
      occurrenceKey:
          (json['occurrence_key'] ?? '${json['id']}:${json['occurrence_date']}')
              .toString(),
      title: (json['title'] ?? '').toString(),
      meetingDate: meetingDate,
      occurrenceDate: occurrenceDate,
      templateMeetingDate: _parseDateOnly(json['template_meeting_date']),
      meetingTime: json['meeting_time']?.toString(),
      meetingMode: (json['meeting_mode'] ?? 'offline').toString(),
      meetingLocationId: _asInt(json['meeting_location_id']),
      meetingLocationName: json['meeting_location_name']?.toString(),
      onlineUrl: json['online_url']?.toString(),
      repeatWeekly: json['repeat_weekly'] == true,
      recurrenceType: (json['recurrence_type'] ?? 'none').toString(),
      recurrenceInterval: _asInt(json['recurrence_interval']) ?? 1,
      recurrenceDaysOfWeek:
          (json['recurrence_days_of_week'] as List? ?? const [])
              .map((e) => _asInt(e))
              .whereType<int>()
              .toList(growable: false),
      recurrenceEndType: (json['recurrence_end_type'] ?? 'never').toString(),
      recurrenceEndDate: _parseDateOnly(json['recurrence_end_date']),
      recurrenceCount: _asInt(json['recurrence_count']),
      agenda: json['agenda']?.toString(),
      result: json['result']?.toString(),
      resultItems: (json['result_items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ScheduledMeetingResultItem.fromJson(
                Map<String, dynamic>.from(e),
              ))
          .toList(growable: false),
      location: json['location']?.toString(),
      isActive: json['is_active'] == null ? true : json['is_active'] == true,
      executedAt: _parseDateTime(json['executed_at']),
      attendanceRecorded: json['attendance_recorded'] == true,
      weekLabel: json['week_label']?.toString(),
      createdBy: _asInt(json['created_by']),
      createdByName: json['created_by_name']?.toString(),
      updatedBy: _asInt(json['updated_by']),
      updatedByName: json['updated_by_name']?.toString(),
      participants: (json['participants'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ScheduledMeetingParticipant.fromJson(
                Map<String, dynamic>.from(e),
              ))
          .toList(growable: false),
      participantCount: _asInt(json['participant_count']) ?? 0,
      presentCount: _asInt(json['present_count']) ?? 0,
      createdAt: _parseDateTime(json['created_at']),
      updatedAt: _parseDateTime(json['updated_at']),
    );
  }

  ScheduledMeeting copyWith({
    int? id,
    String? occurrenceKey,
    String? title,
    DateTime? meetingDate,
    DateTime? occurrenceDate,
    DateTime? templateMeetingDate,
    String? meetingTime,
    String? meetingMode,
    int? meetingLocationId,
    String? meetingLocationName,
    String? onlineUrl,
    bool? repeatWeekly,
    String? recurrenceType,
    int? recurrenceInterval,
    List<int>? recurrenceDaysOfWeek,
    String? recurrenceEndType,
    DateTime? recurrenceEndDate,
    int? recurrenceCount,
    String? agenda,
    String? result,
    List<ScheduledMeetingResultItem>? resultItems,
    String? location,
    bool? isActive,
    DateTime? executedAt,
    bool? attendanceRecorded,
    String? weekLabel,
    int? createdBy,
    String? createdByName,
    int? updatedBy,
    String? updatedByName,
    List<ScheduledMeetingParticipant>? participants,
    int? participantCount,
    int? presentCount,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ScheduledMeeting(
      id: id ?? this.id,
      occurrenceKey: occurrenceKey ?? this.occurrenceKey,
      title: title ?? this.title,
      meetingDate: meetingDate ?? this.meetingDate,
      occurrenceDate: occurrenceDate ?? this.occurrenceDate,
      templateMeetingDate: templateMeetingDate ?? this.templateMeetingDate,
      meetingTime: meetingTime ?? this.meetingTime,
      meetingMode: meetingMode ?? this.meetingMode,
      meetingLocationId: meetingLocationId ?? this.meetingLocationId,
      meetingLocationName: meetingLocationName ?? this.meetingLocationName,
      onlineUrl: onlineUrl ?? this.onlineUrl,
      repeatWeekly: repeatWeekly ?? this.repeatWeekly,
      recurrenceType: recurrenceType ?? this.recurrenceType,
      recurrenceInterval: recurrenceInterval ?? this.recurrenceInterval,
      recurrenceDaysOfWeek: recurrenceDaysOfWeek ?? this.recurrenceDaysOfWeek,
      recurrenceEndType: recurrenceEndType ?? this.recurrenceEndType,
      recurrenceEndDate: recurrenceEndDate ?? this.recurrenceEndDate,
      recurrenceCount: recurrenceCount ?? this.recurrenceCount,
      agenda: agenda ?? this.agenda,
      result: result ?? this.result,
      resultItems: resultItems ?? this.resultItems,
      location: location ?? this.location,
      isActive: isActive ?? this.isActive,
      executedAt: executedAt ?? this.executedAt,
      attendanceRecorded: attendanceRecorded ?? this.attendanceRecorded,
      weekLabel: weekLabel ?? this.weekLabel,
      createdBy: createdBy ?? this.createdBy,
      createdByName: createdByName ?? this.createdByName,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedByName: updatedByName ?? this.updatedByName,
      participants: participants ?? this.participants,
      participantCount: participantCount ?? this.participantCount,
      presentCount: presentCount ?? this.presentCount,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  bool get isOnline => meetingMode == 'online';
  bool get isRecurring => recurrenceType != 'none';
  bool get isCompleted => executedAt != null || attendanceRecorded;

  String get displayLocation => isOnline
      ? (onlineUrl ?? location ?? '-')
      : (meetingLocationName ?? location ?? '-');

  DateTime get startDateTime {
    final time = _parseTimeOfDay(meetingTime);
    return DateTime(
      occurrenceDate.year,
      occurrenceDate.month,
      occurrenceDate.day,
      time.$1,
      time.$2,
    );
  }

  Map<String, dynamic> toCreatePayload() {
    return {
      'title': title.trim(),
      'meeting_date': _toDateString(meetingDate),
      if (meetingTime != null && meetingTime!.trim().isNotEmpty)
        'meeting_time': meetingTime,
      'meeting_mode': meetingMode,
      if (meetingMode == 'offline') 'meeting_location_id': meetingLocationId,
      if (meetingMode == 'online') 'online_url': onlineUrl,
      'recurrence_type': recurrenceType,
      'recurrence_interval': recurrenceInterval,
      if (recurrenceType == 'weekly')
        'recurrence_days_of_week': recurrenceDaysOfWeek,
      'recurrence_end_type': recurrenceEndType,
      if (recurrenceEndType == 'until' && recurrenceEndDate != null)
        'recurrence_end_date': _toDateString(recurrenceEndDate!),
      if (recurrenceEndType == 'count' && recurrenceCount != null)
        'recurrence_count': recurrenceCount,
      if (agenda != null && agenda!.trim().isNotEmpty) 'agenda': agenda!.trim(),
      if (result != null && result!.trim().isNotEmpty) 'result': result!.trim(),
      if (resultItems.isNotEmpty)
        'result_items': resultItems.map((e) => e.toPayload()).toList(),
      'is_active': isActive,
      'participants': participants.map((e) => e.toCreatePayload()).toList(),
    };
  }

  Map<String, dynamic> toAttendancePayload({
    required String? resultText,
    required List<ScheduledMeetingResultItem> items,
    required List<ScheduledMeetingParticipant> attendanceParticipants,
  }) {
    return {
      'occurrence_date': _toDateString(occurrenceDate),
      if (resultText != null && resultText.trim().isNotEmpty)
        'result': resultText.trim(),
      if (items.isNotEmpty)
        'result_items': items.map((e) => e.toPayload()).toList(),
      'participants': attendanceParticipants
          .map(
            (e) => {
              'id': e.id,
              'is_present': e.isPresent,
            },
          )
          .toList(),
    };
  }

  static DateTime? _parseDateOnly(dynamic value) {
    if (value == null) return null;
    final raw = value.toString().trim();
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value == null) return null;
    final raw = value.toString().trim();
    if (raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }

  static (int, int) _parseTimeOfDay(String? raw) {
    if (raw == null || raw.trim().isEmpty) return (0, 0);
    final parts = raw.split(':');
    final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return (hour, minute);
  }

  static String _toDateString(DateTime value) {
    final year = value.year.toString().padLeft(4, '0');
    final month = value.month.toString().padLeft(2, '0');
    final day = value.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }
}

class ScheduledMeetingParticipant {
  final int id;
  final String? employeeId;
  final String? employeeCode;
  final String employeeName;
  final String? employeeEmail;
  final String? employeeCompany;
  final String? employeeSource;
  final bool isPresent;
  final DateTime? checkedInAt;

  const ScheduledMeetingParticipant({
    required this.id,
    this.employeeId,
    this.employeeCode,
    required this.employeeName,
    this.employeeEmail,
    this.employeeCompany,
    this.employeeSource,
    this.isPresent = false,
    this.checkedInAt,
  });

  factory ScheduledMeetingParticipant.fromJson(Map<String, dynamic> json) {
    return ScheduledMeetingParticipant(
      id: ScheduledMeeting._asInt(json['id']) ?? 0,
      employeeId: json['employee_id']?.toString(),
      employeeCode: json['employee_code']?.toString(),
      employeeName: (json['employee_name'] ?? '').toString(),
      employeeEmail: json['employee_email']?.toString(),
      employeeCompany: json['employee_company']?.toString(),
      employeeSource: json['employee_source']?.toString(),
      isPresent: json['is_present'] == true,
      checkedInAt: ScheduledMeeting._parseDateTime(json['checked_in_at']),
    );
  }

  ScheduledMeetingParticipant copyWith({
    int? id,
    String? employeeId,
    String? employeeCode,
    String? employeeName,
    String? employeeEmail,
    String? employeeCompany,
    String? employeeSource,
    bool? isPresent,
    DateTime? checkedInAt,
  }) {
    return ScheduledMeetingParticipant(
      id: id ?? this.id,
      employeeId: employeeId ?? this.employeeId,
      employeeCode: employeeCode ?? this.employeeCode,
      employeeName: employeeName ?? this.employeeName,
      employeeEmail: employeeEmail ?? this.employeeEmail,
      employeeCompany: employeeCompany ?? this.employeeCompany,
      employeeSource: employeeSource ?? this.employeeSource,
      isPresent: isPresent ?? this.isPresent,
      checkedInAt: checkedInAt ?? this.checkedInAt,
    );
  }

  Map<String, dynamic> toCreatePayload() {
    return {
      if (employeeId != null && employeeId!.trim().isNotEmpty)
        'employee_id': employeeId!.trim(),
      if (employeeCode != null && employeeCode!.trim().isNotEmpty)
        'employee_code': employeeCode!.trim(),
      'employee_name': employeeName.trim(),
      if (employeeEmail != null && employeeEmail!.trim().isNotEmpty)
        'employee_email': employeeEmail!.trim(),
      if (employeeCompany != null && employeeCompany!.trim().isNotEmpty)
        'employee_company': employeeCompany!.trim(),
      if (employeeSource != null && employeeSource!.trim().isNotEmpty)
        'employee_source': employeeSource!.trim(),
    };
  }
}

class ScheduledMeetingResultItem {
  final String point;
  final String? pic;
  final DateTime? deadline;

  const ScheduledMeetingResultItem({
    required this.point,
    this.pic,
    this.deadline,
  });

  factory ScheduledMeetingResultItem.fromJson(Map<String, dynamic> json) {
    return ScheduledMeetingResultItem(
      point: (json['point'] ?? '').toString(),
      pic: json['pic']?.toString(),
      deadline: ScheduledMeeting._parseDateOnly(json['deadline']),
    );
  }

  ScheduledMeetingResultItem copyWith({
    String? point,
    String? pic,
    DateTime? deadline,
  }) {
    return ScheduledMeetingResultItem(
      point: point ?? this.point,
      pic: pic ?? this.pic,
      deadline: deadline ?? this.deadline,
    );
  }

  Map<String, dynamic> toPayload() {
    return {
      'point': point.trim(),
      if (pic != null && pic!.trim().isNotEmpty) 'pic': pic!.trim(),
      if (deadline != null)
        'deadline': ScheduledMeeting._toDateString(deadline!),
    };
  }
}
