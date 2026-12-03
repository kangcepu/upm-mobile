import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:upm/models/meeting_location_model.dart';
import 'package:upm/models/scheduled_meeting_model.dart';
import 'package:upm/theme/app_theme.dart';
import 'package:upm/utils/discard_changes.dart';

typedef ScheduledMeetingSaveCallback = Future<void> Function(
  ScheduledMeeting meeting,
);

class ScheduledMeetingFormSheet extends StatefulWidget {
  final ScheduledMeeting? initialMeeting;
  final List<MeetingLocation> meetingLocations;
  final ScheduledMeetingSaveCallback onSave;

  const ScheduledMeetingFormSheet({
    super.key,
    this.initialMeeting,
    required this.meetingLocations,
    required this.onSave,
  });

  @override
  State<ScheduledMeetingFormSheet> createState() =>
      _ScheduledMeetingFormSheetState();
}

class _ScheduledMeetingFormSheetState extends State<ScheduledMeetingFormSheet> {
  final _titleController = TextEditingController();
  final _agendaController = TextEditingController();
  final _resultController = TextEditingController();
  final _onlineUrlController = TextEditingController();
  final List<_ParticipantDraft> _participants = [];
  final List<_ResultItemDraft> _resultItems = [];

  late DateTime _meetingDate;
  TimeOfDay? _meetingTime;
  String _meetingMode = 'offline';
  int? _meetingLocationId;
  String _recurrenceType = 'none';
  int _recurrenceInterval = 1;
  final Set<int> _recurrenceDays = {};
  String _recurrenceEndType = 'never';
  DateTime? _recurrenceEndDate;
  int? _recurrenceCount;
  bool _isActive = true;
  bool _isSaving = false;
  bool _isDirty = false;

  static const _weekdayLabels = <int, String>{
    0: 'Sun',
    1: 'Mon',
    2: 'Tue',
    3: 'Wed',
    4: 'Thu',
    5: 'Fri',
    6: 'Sat',
  };

  @override
  void initState() {
    super.initState();
    final initial = widget.initialMeeting;
    final baseDate = initial?.meetingDate ?? DateTime.now();
    _meetingDate = DateTime(baseDate.year, baseDate.month, baseDate.day);
    _meetingTime = initial?.meetingTime != null
        ? _parseTimeOfDay(initial!.meetingTime!)
        : const TimeOfDay(hour: 9, minute: 0);
    _meetingMode = initial?.meetingMode ?? 'offline';
    _meetingLocationId = initial?.meetingLocationId;
    _recurrenceType = initial?.recurrenceType ?? 'none';
    _recurrenceInterval = initial?.recurrenceInterval ?? 1;
    _recurrenceDays.addAll(initial?.recurrenceDaysOfWeek ?? []);
    _recurrenceEndType = initial?.recurrenceEndType ?? 'never';
    _recurrenceEndDate = initial?.recurrenceEndDate;
    _recurrenceCount = initial?.recurrenceCount;
    _isActive = initial?.isActive ?? true;

    _titleController.text = initial?.title ?? '';
    _agendaController.text = initial?.agenda ?? '';
    _resultController.text = initial?.result ?? '';
    _onlineUrlController.text = initial?.onlineUrl ?? '';

    for (final participant in initial?.participants ?? const []) {
      _participants.add(_ParticipantDraft.fromModel(participant));
    }
    for (final item in initial?.resultItems ?? const []) {
      _resultItems.add(_ResultItemDraft.fromModel(item));
    }

    if (_recurrenceType == 'weekly' && _recurrenceDays.isEmpty) {
      _recurrenceDays.add(_meetingDate.weekday % 7);
    }

    _titleController.addListener(() => _isDirty = true);
    _agendaController.addListener(() => _isDirty = true);
    _resultController.addListener(() => _isDirty = true);
    _onlineUrlController.addListener(() => _isDirty = true);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _agendaController.dispose();
    _resultController.dispose();
    _onlineUrlController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _meetingDate,
      firstDate: DateTime(2024),
      lastDate: DateTime(2040),
    );
    if (picked == null) return;
    setState(() {
      _meetingDate = DateTime(picked.year, picked.month, picked.day);
      if (_recurrenceType == 'weekly' && _recurrenceDays.isEmpty) {
        _recurrenceDays.add(_meetingDate.weekday % 7);
      }
      _isDirty = true;
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _meetingTime ?? const TimeOfDay(hour: 9, minute: 0),
    );
    if (picked == null) return;
    setState(() {
      _meetingTime = picked;
      _isDirty = true;
    });
  }

  Future<void> _pickRecurrenceEndDate() async {
    final initialDate =
        _recurrenceEndDate ?? _meetingDate.add(const Duration(days: 7));
    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: _meetingDate,
      lastDate: DateTime(2040),
    );
    if (picked == null) return;
    setState(() {
      _recurrenceEndDate = DateTime(picked.year, picked.month, picked.day);
      _isDirty = true;
    });
  }

  Future<void> _addParticipant(
      [_ParticipantDraft? existing, int? index]) async {
    final draft = existing?.copy() ?? _ParticipantDraft.empty();
    final nameController = TextEditingController(text: draft.employeeName);
    final emailController =
        TextEditingController(text: draft.employeeEmail ?? '');
    final companyController =
        TextEditingController(text: draft.employeeCompany ?? '');
    final sourceController =
        TextEditingController(text: draft.employeeSource ?? '');
    final codeController =
        TextEditingController(text: draft.employeeCode ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.light.surface,
        title: Text(
          existing == null ? 'Tambah Peserta' : 'Edit Peserta',
          style: TextStyle(color: AppColors.light.textPrimary),
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildDialogInput(nameController, 'Nama'),
              const SizedBox(height: 10),
              _buildDialogInput(emailController, 'Email'),
              const SizedBox(height: 10),
              _buildDialogInput(companyController, 'Perusahaan'),
              const SizedBox(height: 10),
              _buildDialogInput(sourceController, 'Sumber'),
              const SizedBox(height: 10),
              _buildDialogInput(codeController, 'Kode Pegawai'),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () {
              if (nameController.text.trim().isEmpty) return;
              draft.employeeName = nameController.text.trim();
              draft.employeeEmail = _nullIfEmpty(emailController.text);
              draft.employeeCompany = _nullIfEmpty(companyController.text);
              draft.employeeSource = _nullIfEmpty(sourceController.text);
              draft.employeeCode = _nullIfEmpty(codeController.text);
              Navigator.pop(context, true);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    );

    nameController.dispose();
    emailController.dispose();
    companyController.dispose();
    sourceController.dispose();
    codeController.dispose();

    if (saved != true || !mounted) return;

    setState(() {
      if (index != null) {
        _participants[index] = draft;
      } else {
        _participants.add(draft);
      }
      _isDirty = true;
    });
  }

  Future<void> _addResultItem([_ResultItemDraft? existing, int? index]) async {
    final draft = existing?.copy() ?? _ResultItemDraft.empty();
    final pointController = TextEditingController(text: draft.point);
    final picController = TextEditingController(text: draft.pic ?? '');
    DateTime? deadline = draft.deadline;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setLocalState) => AlertDialog(
          backgroundColor: AppColors.light.surface,
          title: Text(
            existing == null ? 'Tambah Action Item' : 'Edit Action Item',
            style: TextStyle(color: AppColors.light.textPrimary),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildDialogInput(pointController, 'Poin'),
                const SizedBox(height: 10),
                _buildDialogInput(picController, 'PIC'),
                const SizedBox(height: 10),
                ListTile(
                  dense: true,
                  tileColor: AppColors.light.surfaceAlt,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  title: Text(
                    'Deadline',
                    style: TextStyle(color: AppColors.light.textMuted),
                  ),
                  subtitle: Text(
                    deadline == null
                        ? 'Belum dipilih'
                        : DateFormat('dd MMM yyyy').format(deadline!),
                    style: TextStyle(color: AppColors.light.textPrimary),
                  ),
                  trailing: Icon(Icons.event, color: AppColors.light.textPrimary),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: deadline ?? _meetingDate,
                      firstDate: _meetingDate,
                      lastDate: DateTime(2040),
                    );
                    if (picked == null) return;
                    setLocalState(() {
                      deadline =
                          DateTime(picked.year, picked.month, picked.day);
                    });
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () {
                if (pointController.text.trim().isEmpty) return;
                draft.point = pointController.text.trim();
                draft.pic = _nullIfEmpty(picController.text);
                draft.deadline = deadline;
                Navigator.pop(context, true);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    pointController.dispose();
    picController.dispose();
    if (saved != true || !mounted) return;

    setState(() {
      if (index != null) {
        _resultItems[index] = draft;
      } else {
        _resultItems.add(draft);
      }
      _isDirty = true;
    });
  }

  String? _nullIfEmpty(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  TimeOfDay _parseTimeOfDay(String raw) {
    final parts = raw.split(':');
    final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
    final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
    return TimeOfDay(hour: hour, minute: minute);
  }

  Future<void> _submit() async {
    if (_titleController.text.trim().isEmpty) {
      _showError('Judul meeting wajib diisi');
      return;
    }
    if (_meetingMode == 'offline' && _meetingLocationId == null) {
      _showError('Pilih lokasi meeting untuk mode offline');
      return;
    }
    if (_meetingMode == 'online' && _onlineUrlController.text.trim().isEmpty) {
      _showError('Link online wajib diisi');
      return;
    }
    if (_recurrenceType == 'weekly' && _recurrenceDays.isEmpty) {
      _showError('Pilih minimal satu hari pengulangan');
      return;
    }
    if (_recurrenceType != 'none' &&
        _recurrenceEndType == 'until' &&
        _recurrenceEndDate == null) {
      _showError('Tanggal akhir pengulangan wajib diisi');
      return;
    }
    if (_recurrenceType != 'none' &&
        _recurrenceEndType == 'count' &&
        (_recurrenceCount == null || _recurrenceCount! < 1)) {
      _showError('Jumlah pengulangan wajib diisi');
      return;
    }

    setState(() => _isSaving = true);
    try {
      final meeting = ScheduledMeeting(
        id: widget.initialMeeting?.id ?? 0,
        occurrenceKey: widget.initialMeeting?.occurrenceKey ?? '',
        title: _titleController.text.trim(),
        meetingDate: _meetingDate,
        occurrenceDate: widget.initialMeeting?.occurrenceDate ?? _meetingDate,
        templateMeetingDate: widget.initialMeeting?.templateMeetingDate,
        meetingTime: _meetingTime == null
            ? null
            : '${_meetingTime!.hour.toString().padLeft(2, '0')}:${_meetingTime!.minute.toString().padLeft(2, '0')}',
        meetingMode: _meetingMode,
        meetingLocationId:
            _meetingMode == 'offline' ? _meetingLocationId : null,
        meetingLocationName: widget.meetingLocations
                .where((e) => e.id == _meetingLocationId)
                .map((e) => e.name)
                .cast<String?>()
                .isEmpty
            ? null
            : widget.meetingLocations
                .where((e) => e.id == _meetingLocationId)
                .map((e) => e.name)
                .first,
        onlineUrl:
            _meetingMode == 'online' ? _onlineUrlController.text.trim() : null,
        repeatWeekly: _recurrenceType == 'weekly',
        recurrenceType: _recurrenceType,
        recurrenceInterval: _recurrenceInterval,
        recurrenceDaysOfWeek: _recurrenceDays.toList()..sort(),
        recurrenceEndType:
            _recurrenceType == 'none' ? 'never' : _recurrenceEndType,
        recurrenceEndDate:
            _recurrenceType == 'none' ? null : _recurrenceEndDate,
        recurrenceCount: _recurrenceType == 'none' ? null : _recurrenceCount,
        agenda: _nullIfEmpty(_agendaController.text),
        result: _nullIfEmpty(_resultController.text),
        resultItems:
            _resultItems.map((e) => e.toModel()).toList(growable: false),
        location: null,
        isActive: _isActive,
        executedAt: widget.initialMeeting?.executedAt,
        attendanceRecorded: widget.initialMeeting?.attendanceRecorded ?? false,
        weekLabel: widget.initialMeeting?.weekLabel,
        createdBy: widget.initialMeeting?.createdBy,
        createdByName: widget.initialMeeting?.createdByName,
        updatedBy: widget.initialMeeting?.updatedBy,
        updatedByName: widget.initialMeeting?.updatedByName,
        participants:
            _participants.map((e) => e.toModel()).toList(growable: false),
        participantCount: _participants.length,
        presentCount: widget.initialMeeting?.presentCount ?? 0,
        createdAt: widget.initialMeeting?.createdAt,
        updatedAt: widget.initialMeeting?.updatedAt,
      );

      await widget.onSave(meeting);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      _showError('Gagal menyimpan meeting: $e');
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFF56565),
      ),
    );
  }

  Widget _buildDialogInput(TextEditingController controller, String label) {
    return TextField(
      controller: controller,
      style: TextStyle(color: AppColors.light.textPrimary),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: AppColors.light.textMuted),
        filled: true,
        fillColor: AppColors.light.surfaceAlt,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).viewInsets.bottom;

    return UnsavedChangesGuard(
      isDirty: _isDirty,
      child: Container(
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, bottom + 16),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text(
                      widget.initialMeeting == null
                          ? 'Tambah Scheduled Meeting'
                          : 'Edit Scheduled Meeting',
                      style: TextStyle(
                        color: AppColors.light.textPrimary,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: Icon(Icons.close, color: AppColors.light.textPrimary),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _titleController,
                  style: TextStyle(color: AppColors.light.textPrimary),
                  decoration: _inputDeco('Judul Meeting'),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        tileColor: AppColors.light.surfaceAlt,
                        title: Text(
                          'Tanggal',
                          style: TextStyle(color: AppColors.light.textMuted),
                        ),
                        subtitle: Text(
                          DateFormat('EEE, dd MMM yyyy').format(_meetingDate),
                          style: TextStyle(color: AppColors.light.textPrimary),
                        ),
                        onTap: _pickDate,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ListTile(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        tileColor: AppColors.light.surfaceAlt,
                        title: Text(
                          'Jam',
                          style: TextStyle(color: AppColors.light.textMuted),
                        ),
                        subtitle: Text(
                          _meetingTime == null
                              ? '-'
                              : _meetingTime!.format(context),
                          style: TextStyle(color: AppColors.light.textPrimary),
                        ),
                        onTap: _pickTime,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  style: ButtonStyle(
                    backgroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? const Color(0xFF2563EB)
                          : AppColors.light.surfaceAlt,
                    ),
                    foregroundColor: WidgetStateProperty.resolveWith(
                      (states) => states.contains(WidgetState.selected)
                          ? Colors.white
                          : AppColors.light.textPrimary,
                    ),
                  ),
                  segments: const [
                    ButtonSegment<String>(
                      value: 'offline',
                      label: Text('Offline'),
                      icon: Icon(Icons.place_outlined),
                    ),
                    ButtonSegment<String>(
                      value: 'online',
                      label: Text('Online'),
                      icon: Icon(Icons.videocam_outlined),
                    ),
                  ],
                  selected: {_meetingMode},
                  onSelectionChanged: (value) {
                    setState(() {
                      _meetingMode = value.first;
                      _isDirty = true;
                    });
                  },
                ),
                const SizedBox(height: 10),
                if (_meetingMode == 'offline')
                  DropdownButtonFormField<int>(
                    initialValue: _meetingLocationId,
                    dropdownColor: AppColors.light.surface,
                    style: TextStyle(color: AppColors.light.textPrimary),
                    decoration: _inputDeco('Lokasi Meeting'),
                    items: widget.meetingLocations
                        .map(
                          (e) => DropdownMenuItem<int>(
                            value: e.id,
                            child: Text(e.name),
                          ),
                        )
                        .toList(),
                    onChanged: (value) => setState(() {
                      _meetingLocationId = value;
                      _isDirty = true;
                    }),
                  )
                else
                  TextField(
                    controller: _onlineUrlController,
                    style: TextStyle(color: AppColors.light.textPrimary),
                    decoration: _inputDeco('Link Meeting Online'),
                  ),
                const SizedBox(height: 10),
                TextField(
                  controller: _agendaController,
                  minLines: 2,
                  maxLines: 4,
                  style: TextStyle(color: AppColors.light.textPrimary),
                  decoration: _inputDeco('Agenda'),
                ),
                const SizedBox(height: 14),
                Text(
                  'Pengulangan',
                  style: TextStyle(
                    color: AppColors.light.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: _recurrenceType,
                  dropdownColor: AppColors.light.surface,
                  style: TextStyle(color: AppColors.light.textPrimary),
                  decoration: _inputDeco('Tipe Pengulangan'),
                  items: const [
                    DropdownMenuItem(value: 'none', child: Text('Sekali')),
                    DropdownMenuItem(value: 'daily', child: Text('Harian')),
                    DropdownMenuItem(value: 'weekly', child: Text('Mingguan')),
                    DropdownMenuItem(value: 'monthly', child: Text('Bulanan')),
                  ],
                  onChanged: (value) {
                    setState(() {
                      _recurrenceType = value ?? 'none';
                      if (_recurrenceType == 'weekly' &&
                          _recurrenceDays.isEmpty) {
                        _recurrenceDays.add(_meetingDate.weekday % 7);
                      }
                      _isDirty = true;
                    });
                  },
                ),
                if (_recurrenceType != 'none') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: _recurrenceInterval,
                    dropdownColor: AppColors.light.surface,
                    style: TextStyle(color: AppColors.light.textPrimary),
                    decoration: _inputDeco('Interval'),
                    items: List.generate(
                      12,
                      (index) => DropdownMenuItem<int>(
                        value: index + 1,
                        child: Text('${index + 1}'),
                      ),
                    ),
                    onChanged: (value) => setState(() {
                      _recurrenceInterval = value ?? 1;
                      _isDirty = true;
                    }),
                  ),
                ],
                if (_recurrenceType == 'weekly') ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: _weekdayLabels.entries.map((entry) {
                      final selected = _recurrenceDays.contains(entry.key);
                      return FilterChip(
                        selected: selected,
                        label: Text(entry.value),
                        onSelected: (value) {
                          setState(() {
                            if (value) {
                              _recurrenceDays.add(entry.key);
                            } else {
                              _recurrenceDays.remove(entry.key);
                            }
                            _isDirty = true;
                          });
                        },
                        selectedColor: const Color(0xFF2563EB),
                        backgroundColor: AppColors.light.surfaceAlt,
                        labelStyle: TextStyle(
                          color: selected
                              ? Colors.white
                              : AppColors.light.textPrimary,
                        ),
                        checkmarkColor: Colors.white,
                      );
                    }).toList(),
                  ),
                ],
                if (_recurrenceType != 'none') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: _recurrenceEndType,
                    dropdownColor: AppColors.light.surface,
                    style: TextStyle(color: AppColors.light.textPrimary),
                    decoration: _inputDeco('Akhir Pengulangan'),
                    items: const [
                      DropdownMenuItem(
                          value: 'never', child: Text('Tidak ada')),
                      DropdownMenuItem(
                          value: 'until', child: Text('Sampai tanggal')),
                      DropdownMenuItem(
                          value: 'count', child: Text('Jumlah kejadian')),
                    ],
                    onChanged: (value) => setState(() {
                      _recurrenceEndType = value ?? 'never';
                      _isDirty = true;
                    }),
                  ),
                ],
                if (_recurrenceType != 'none' &&
                    _recurrenceEndType == 'until') ...[
                  const SizedBox(height: 10),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    tileColor: AppColors.light.surfaceAlt,
                    title: Text(
                      'Tanggal Akhir',
                      style: TextStyle(color: AppColors.light.textMuted),
                    ),
                    subtitle: Text(
                      _recurrenceEndDate == null
                          ? 'Pilih tanggal'
                          : DateFormat('dd MMM yyyy')
                              .format(_recurrenceEndDate!),
                      style: TextStyle(color: AppColors.light.textPrimary),
                    ),
                    onTap: _pickRecurrenceEndDate,
                  ),
                ],
                if (_recurrenceType != 'none' &&
                    _recurrenceEndType == 'count') ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: _recurrenceCount,
                    dropdownColor: AppColors.light.surface,
                    style: TextStyle(color: AppColors.light.textPrimary),
                    decoration: _inputDeco('Jumlah Pengulangan'),
                    items: List.generate(
                      24,
                      (index) => DropdownMenuItem<int>(
                        value: index + 1,
                        child: Text('${index + 1}'),
                      ),
                    ),
                    onChanged: (value) => setState(() {
                      _recurrenceCount = value;
                      _isDirty = true;
                    }),
                  ),
                ],
                const SizedBox(height: 14),
                _buildSectionHeader(
                  'Peserta',
                  'Tambah peserta meeting',
                  onAdd: () => _addParticipant(),
                ),
                if (_participants.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Belum ada peserta',
                      style: TextStyle(color: AppColors.light.textMuted),
                    ),
                  )
                else
                  ..._participants.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final participant = entry.value;
                    return _buildInlineCard(
                      title: participant.employeeName,
                      subtitle: [
                        participant.employeeEmail,
                        participant.employeeCompany,
                      ]
                          .whereType<String>()
                          .where((e) => e.isNotEmpty)
                          .join(' • '),
                      onEdit: () => _addParticipant(participant, idx),
                      onDelete: () => setState(() {
                        _participants.removeAt(idx);
                        _isDirty = true;
                      }),
                    );
                  }),
                const SizedBox(height: 14),
                _buildSectionHeader(
                  'Action Items',
                  'Opsional untuk follow-up hasil meeting',
                  onAdd: () => _addResultItem(),
                ),
                if (_resultItems.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Belum ada action item',
                      style: TextStyle(color: AppColors.light.textMuted),
                    ),
                  )
                else
                  ..._resultItems.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    return _buildInlineCard(
                      title: item.point,
                      subtitle: [
                        if (item.pic != null) 'PIC: ${item.pic}',
                        if (item.deadline != null)
                          'Deadline: ${DateFormat('dd MMM yyyy').format(item.deadline!)}',
                      ].join(' • '),
                      onEdit: () => _addResultItem(item, idx),
                      onDelete: () => setState(() {
                        _resultItems.removeAt(idx);
                        _isDirty = true;
                      }),
                    );
                  }),
                const SizedBox(height: 10),
                TextField(
                  controller: _resultController,
                  minLines: 2,
                  maxLines: 4,
                  style: TextStyle(color: AppColors.light.textPrimary),
                  decoration: _inputDeco('Catatan Hasil Meeting (opsional)'),
                ),
                const SizedBox(height: 10),
                SwitchListTile(
                  value: _isActive,
                  activeThumbColor: const Color(0xFF2563EB),
                  tileColor: AppColors.light.surfaceAlt,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  title: Text(
                    'Meeting aktif',
                    style: TextStyle(color: AppColors.light.textPrimary),
                  ),
                  subtitle: Text(
                    'Meeting inactive tidak muncul di default list',
                    style: TextStyle(color: AppColors.light.textMuted),
                  ),
                  onChanged: (value) => setState(() {
                    _isActive = value;
                    _isDirty = true;
                  }),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _isSaving ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(
                      widget.initialMeeting == null
                          ? 'Simpan Meeting'
                          : 'Update Meeting',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildSectionHeader(
    String title,
    String subtitle, {
    required VoidCallback onAdd,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: AppColors.light.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  color: AppColors.light.textMuted,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        TextButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.add, size: 18),
          label: const Text('Tambah'),
        ),
      ],
    );
  }

  Widget _buildInlineCard({
    required String title,
    required String subtitle,
    required VoidCallback onEdit,
    required VoidCallback onDelete,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.light.surfaceAlt,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: AppColors.light.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (subtitle.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: AppColors.light.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          IconButton(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined, color: Color(0xFF63B3ED)),
          ),
          IconButton(
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline, color: Color(0xFFF56565)),
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDeco(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: TextStyle(color: AppColors.light.textMuted),
      filled: true,
      fillColor: AppColors.light.surfaceAlt,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    );
  }
}

class _ParticipantDraft {
  _ParticipantDraft({
    this.id = 0,
    this.employeeId,
    this.employeeCode,
    required this.employeeName,
    this.employeeEmail,
    this.employeeCompany,
    this.employeeSource,
  });

  int id;
  String? employeeId;
  String? employeeCode;
  String employeeName;
  String? employeeEmail;
  String? employeeCompany;
  String? employeeSource;

  factory _ParticipantDraft.empty() => _ParticipantDraft(employeeName: '');

  factory _ParticipantDraft.fromModel(ScheduledMeetingParticipant model) {
    return _ParticipantDraft(
      id: model.id,
      employeeId: model.employeeId,
      employeeCode: model.employeeCode,
      employeeName: model.employeeName,
      employeeEmail: model.employeeEmail,
      employeeCompany: model.employeeCompany,
      employeeSource: model.employeeSource,
    );
  }

  _ParticipantDraft copy() => _ParticipantDraft(
        id: id,
        employeeId: employeeId,
        employeeCode: employeeCode,
        employeeName: employeeName,
        employeeEmail: employeeEmail,
        employeeCompany: employeeCompany,
        employeeSource: employeeSource,
      );

  ScheduledMeetingParticipant toModel() => ScheduledMeetingParticipant(
        id: id,
        employeeId: employeeId,
        employeeCode: employeeCode,
        employeeName: employeeName,
        employeeEmail: employeeEmail,
        employeeCompany: employeeCompany,
        employeeSource: employeeSource,
      );
}

class _ResultItemDraft {
  _ResultItemDraft({
    required this.point,
    this.pic,
    this.deadline,
  });

  String point;
  String? pic;
  DateTime? deadline;

  factory _ResultItemDraft.empty() => _ResultItemDraft(point: '');

  factory _ResultItemDraft.fromModel(ScheduledMeetingResultItem model) {
    return _ResultItemDraft(
      point: model.point,
      pic: model.pic,
      deadline: model.deadline,
    );
  }

  _ResultItemDraft copy() => _ResultItemDraft(
        point: point,
        pic: pic,
        deadline: deadline,
      );

  ScheduledMeetingResultItem toModel() => ScheduledMeetingResultItem(
        point: point,
        pic: pic,
        deadline: deadline,
      );
}
