import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:upm/models/scheduled_meeting_model.dart';
import 'package:upm/theme/app_theme.dart';

typedef ScheduledMeetingAttendanceSaveCallback = Future<void> Function({
  required List<ScheduledMeetingParticipant> participants,
  required String? resultText,
  required List<ScheduledMeetingResultItem> resultItems,
});

class ScheduledMeetingAttendanceSheet extends StatefulWidget {
  final ScheduledMeeting meeting;
  final ScheduledMeetingAttendanceSaveCallback onSave;

  const ScheduledMeetingAttendanceSheet({
    super.key,
    required this.meeting,
    required this.onSave,
  });

  @override
  State<ScheduledMeetingAttendanceSheet> createState() =>
      _ScheduledMeetingAttendanceSheetState();
}

class _ScheduledMeetingAttendanceSheetState
    extends State<ScheduledMeetingAttendanceSheet> {
  late List<ScheduledMeetingParticipant> _participants;
  late List<_ResultItemDraft> _resultItems;
  late TextEditingController _resultController;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _participants = widget.meeting.participants
        .map((e) => e.copyWith())
        .toList(growable: true);
    _resultItems = widget.meeting.resultItems
        .map((e) => _ResultItemDraft.fromModel(e))
        .toList(growable: true);
    _resultController =
        TextEditingController(text: widget.meeting.result ?? '');
  }

  @override
  void dispose() {
    _resultController.dispose();
    super.dispose();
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
                _input(pointController, 'Poin'),
                const SizedBox(height: 10),
                _input(picController, 'PIC'),
                const SizedBox(height: 10),
                ListTile(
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
                      initialDate: deadline ?? widget.meeting.occurrenceDate,
                      firstDate: widget.meeting.occurrenceDate,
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
    });
  }

  String? _nullIfEmpty(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _submit() async {
    if (_participants.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Peserta meeting tidak boleh kosong'),
          backgroundColor: Color(0xFFF56565),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      await widget.onSave(
        participants: _participants,
        resultText: _nullIfEmpty(_resultController.text),
        resultItems:
            _resultItems.map((e) => e.toModel()).toList(growable: false),
      );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan attendance: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Widget _input(TextEditingController controller, String label) {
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

    return Container(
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
                      'Attendance & Result',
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
                Text(
                  '${widget.meeting.title} • ${DateFormat('EEE, dd MMM yyyy').format(widget.meeting.occurrenceDate)}',
                  style: TextStyle(color: AppColors.light.textMuted),
                ),
                const SizedBox(height: 16),
                Text(
                  'Peserta',
                  style: TextStyle(
                    color: AppColors.light.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                ..._participants.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final participant = entry.value;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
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
                                participant.employeeName,
                                style: TextStyle(
                                  color: AppColors.light.textPrimary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                participant.employeeCompany ??
                                    participant.employeeEmail ??
                                    '-',
                                style: TextStyle(
                                  color: AppColors.light.textMuted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: participant.isPresent,
                          activeThumbColor: const Color(0xFF48BB78),
                          onChanged: (value) {
                            setState(() {
                              _participants[idx] = participant.copyWith(
                                isPresent: value,
                              );
                            });
                          },
                        ),
                      ],
                    ),
                  );
                }),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Action Items',
                        style: TextStyle(
                          color: AppColors.light.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _addResultItem(),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Tambah'),
                    ),
                  ],
                ),
                if (_resultItems.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Belum ada action item',
                      style: TextStyle(color: AppColors.light.textMuted),
                    ),
                  )
                else
                  ..._resultItems.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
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
                                  item.point,
                                  style: TextStyle(
                                    color: AppColors.light.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  [
                                    if (item.pic != null) 'PIC: ${item.pic}',
                                    if (item.deadline != null)
                                      'Deadline: ${DateFormat('dd MMM yyyy').format(item.deadline!)}',
                                  ].join(' • '),
                                  style: TextStyle(
                                    color: AppColors.light.textMuted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => _addResultItem(item, idx),
                            icon: const Icon(
                              Icons.edit_outlined,
                              color: Color(0xFF63B3ED),
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              setState(() => _resultItems.removeAt(idx));
                            },
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Color(0xFFF56565),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                const SizedBox(height: 10),
                TextField(
                  controller: _resultController,
                  minLines: 3,
                  maxLines: 5,
                  style: TextStyle(color: AppColors.light.textPrimary),
                  decoration: InputDecoration(
                    labelText: 'Ringkasan Hasil Meeting',
                    labelStyle: TextStyle(color: AppColors.light.textMuted),
                    filled: true,
                    fillColor: AppColors.light.surfaceAlt,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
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
                    label: const Text('Simpan Attendance'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
