import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:upm/models/content_planner_item.dart';
import 'package:upm/models/project_model.dart';
import 'package:upm/services/sync_service.dart';
import 'package:upm/theme/app_theme.dart';
import 'package:upm/widgets/skeleton_loader.dart';

class ContentPlannerScreen extends StatefulWidget {
  final String token;

  const ContentPlannerScreen({super.key, required this.token});

  @override
  State<ContentPlannerScreen> createState() => _ContentPlannerScreenState();
}

class _ContentPlannerScreenState extends State<ContentPlannerScreen> {
  final _syncService = SyncService.instance;

  bool _isLoading = true;
  String? _error;
  DateTime _focusDate = DateTime.now();
  String _viewMode = 'month';
  int? _selectedProjectId;

  List<Project> _projects = [];
  List<ContentPlannerItem> _items = [];
  DateTime? _windowStart;
  DateTime? _windowEnd;

  int get _total => _items.length;
  int get _published =>
      _items.where((e) => e.status.toLowerCase() == 'published').length;
  int get _review =>
      _items.where((e) => e.status.toLowerCase() == 'review').length;
  int get _scheduled =>
      _items.where((e) => e.status.toLowerCase() == 'scheduled').length;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final projects = await _syncService.getProjects();
      final data = await _syncService.getContentPlannerItems(
        focusDate: _focusDate,
        view: _viewMode,
        projectId: _selectedProjectId,
      );
      DateTime start;
      DateTime end;
      if (_viewMode == 'week') {
        final weekday = _focusDate.weekday;
        start = DateTime(_focusDate.year, _focusDate.month, _focusDate.day)
            .subtract(Duration(days: weekday - 1));
        end = start.add(const Duration(days: 6));
      } else {
        final first = DateTime(_focusDate.year, _focusDate.month, 1);
        final last = DateTime(_focusDate.year, _focusDate.month + 1, 0);
        final leftPad = first.weekday - 1;
        final rightPad = 7 - last.weekday;
        start = first.subtract(Duration(days: leftPad));
        end = last.add(Duration(days: rightPad));
      }

      if (!mounted) return;
      setState(() {
        _projects = projects;
        _items = data;
        _windowStart = start.toLocal();
        _windowEnd = end.toLocal();
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceAll('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  Future<void> _deleteItem(ContentPlannerItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.light.surface,
        title:
            Text('Hapus Konten', style: TextStyle(color: AppColors.light.textPrimary)),
        content: Text(
          'Hapus "${item.title}"?',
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
                backgroundColor: const Color(0xFFF56565)),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _syncService.deleteContentPlannerItem(item.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Konten dihapus'),
          backgroundColor: Color(0xFF48BB78),
        ),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menghapus: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    }
  }

  Future<void> _openItemForm(
      {DateTime? defaultDate, ContentPlannerItem? item}) async {
    final titleController = TextEditingController(text: item?.title ?? '');
    final channelController = TextEditingController(text: item?.channel ?? '');
    final contentController = TextEditingController(text: item?.content ?? '');
    final captionController = TextEditingController(text: item?.caption ?? '');
    final resultController =
        TextEditingController(text: item?.resultNote ?? '');
    final contentLinkController =
        TextEditingController(text: item?.contentLink ?? '');
    final assetLinkController =
        TextEditingController(text: item?.assetLink ?? '');

    var status = (item?.status ?? 'idea').toLowerCase();
    var selectedProject = item?.projectId ??
        _selectedProjectId ??
        (_projects.isNotEmpty ? _projects.first.id : 0);
    var selectedDate = item?.plannedFor ?? defaultDate ?? DateTime.now();

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.light.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (context) {
        final bottom = MediaQuery.of(context).viewInsets.bottom;
        return StatefulBuilder(
          builder: (context, setSheetState) => Padding(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottom + 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        item == null ? 'Tambah Konten' : 'Edit Konten',
                        style: TextStyle(
                          color: AppColors.light.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        onPressed: () => Navigator.pop(context, false),
                        icon: Icon(Icons.close, color: AppColors.light.textSecondary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _buildInput(controller: titleController, label: 'Judul'),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    value: selectedProject == 0 ? null : selectedProject,
                    dropdownColor: AppColors.light.surface,
                    style: TextStyle(color: AppColors.light.textPrimary),
                    decoration: _inputDeco('Project'),
                    items: _projects
                        .map(
                          (p) => DropdownMenuItem<int>(
                            value: p.id,
                            child: Text(p.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) =>
                        setSheetState(() => selectedProject = v ?? 0),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _buildInput(
                          controller: channelController,
                          label: 'Channel',
                          hint: 'Tiktok / IG / Youtube',
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: status,
                          dropdownColor: AppColors.light.surface,
                          style: TextStyle(color: AppColors.light.textPrimary),
                          decoration: _inputDeco('Status'),
                          items: const [
                            DropdownMenuItem(
                                value: 'idea', child: Text('Idea')),
                            DropdownMenuItem(
                                value: 'draft', child: Text('Draft')),
                            DropdownMenuItem(
                                value: 'review', child: Text('Review')),
                            DropdownMenuItem(
                                value: 'scheduled', child: Text('Scheduled')),
                            DropdownMenuItem(
                                value: 'published', child: Text('Published')),
                          ],
                          onChanged: (v) =>
                              setSheetState(() => status = v ?? 'idea'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    tileColor: AppColors.light.surfaceAlt,
                    title: Text('Jadwal',
                        style: TextStyle(color: AppColors.light.textMuted)),
                    subtitle: Text(
                      DateFormat('EEE, dd MMM yyyy HH:mm').format(selectedDate),
                      style: TextStyle(
                        color: AppColors.light.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing:
                        Icon(Icons.calendar_month, color: AppColors.light.textSecondary),
                    onTap: () async {
                      final pickedDate = await showDatePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: DateTime(2035),
                        initialDate: selectedDate,
                      );
                      if (pickedDate == null) return;
                      if (!context.mounted) return;
                      final pickedTime = await showTimePicker(
                        context: context,
                        initialTime: TimeOfDay.fromDateTime(selectedDate),
                      );
                      if (pickedTime == null) return;
                      setSheetState(() {
                        selectedDate = DateTime(
                          pickedDate.year,
                          pickedDate.month,
                          pickedDate.day,
                          pickedTime.hour,
                          pickedTime.minute,
                        );
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  _buildInput(
                      controller: contentController,
                      label: 'Konten',
                      maxLines: 3),
                  const SizedBox(height: 10),
                  _buildInput(
                      controller: captionController,
                      label: 'Caption',
                      maxLines: 2),
                  const SizedBox(height: 10),
                  _buildInput(
                      controller: resultController,
                      label: 'Result Note',
                      maxLines: 2),
                  const SizedBox(height: 10),
                  _buildInput(
                      controller: contentLinkController, label: 'Content Link'),
                  const SizedBox(height: 10),
                  _buildInput(
                      controller: assetLinkController, label: 'Asset Link'),
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        if (titleController.text.trim().isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Judul wajib diisi'),
                              backgroundColor: Color(0xFFF56565),
                            ),
                          );
                          return;
                        }
                        if (selectedProject <= 0) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Project wajib dipilih'),
                              backgroundColor: Color(0xFFF56565),
                            ),
                          );
                          return;
                        }

                        try {
                          if (item == null) {
                            await _syncService.createContentPlannerItem(
                              projectId: selectedProject,
                              plannedFor: selectedDate,
                              title: titleController.text.trim(),
                              status: status,
                              channel: channelController.text.trim(),
                              content: contentController.text.trim(),
                              caption: captionController.text.trim(),
                              resultNote: resultController.text.trim(),
                              contentLink: contentLinkController.text.trim(),
                              assetLink: assetLinkController.text.trim(),
                            );
                          } else {
                            await _syncService.updateContentPlannerItem(
                              item.copyWith(
                                projectId: selectedProject,
                                title: titleController.text.trim(),
                                status: status,
                                plannedFor: selectedDate,
                                channel: channelController.text.trim(),
                                content: contentController.text.trim(),
                                caption: captionController.text.trim(),
                                resultNote: resultController.text.trim(),
                                contentLink: contentLinkController.text.trim(),
                                assetLink: assetLinkController.text.trim(),
                              ),
                            );
                          }
                          if (!context.mounted) return;
                          Navigator.pop(context, true);
                        } catch (e) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Gagal menyimpan: $e'),
                              backgroundColor: const Color(0xFFF56565),
                            ),
                          );
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                      icon: const Icon(Icons.save_outlined),
                      label: Text(
                          item == null ? 'Simpan Konten' : 'Update Konten'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    if (saved == true) {
      await _load();
    }
  }

  List<DateTime> _daysInWindow() {
    final start =
        _windowStart ?? DateTime(_focusDate.year, _focusDate.month, 1);
    final end = _windowEnd ??
        DateTime(_focusDate.year, _focusDate.month + 1, 0, 23, 59, 59);

    final days = <DateTime>[];
    var d = DateTime(start.year, start.month, start.day);
    final endOnly = DateTime(end.year, end.month, end.day);
    while (!d.isAfter(endOnly)) {
      days.add(d);
      d = d.add(const Duration(days: 1));
    }
    return days;
  }

  List<ContentPlannerItem> _itemsForDay(DateTime day) {
    final dayOnly = DateTime(day.year, day.month, day.day);
    return _items.where((e) {
      final p =
          DateTime(e.plannedFor.year, e.plannedFor.month, e.plannedFor.day);
      return p == dayOnly;
    }).toList()
      ..sort((a, b) => a.plannedFor.compareTo(b.plannedFor));
  }

  Color _statusColor(String status) {
    switch (status.toLowerCase()) {
      case 'published':
        return const Color(0xFF10B981);
      case 'review':
        return const Color(0xFFF59E0B);
      case 'scheduled':
        return const Color(0xFF2563EB);
      case 'draft':
        return const Color(0xFF8B5CF6);
      default:
        return const Color(0xFF94A3B8);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.light.background,
      appBar: AppBar(
        backgroundColor: AppColors.light.background,
        foregroundColor: AppColors.light.textPrimary,
        title: const Text('Content Planner'),
        actions: [
          IconButton(
            tooltip: 'Previous',
            onPressed: () {
              setState(() {
                _focusDate = _viewMode == 'week'
                    ? _focusDate.subtract(const Duration(days: 7))
                    : DateTime(
                        _focusDate.year, _focusDate.month - 1, _focusDate.day);
              });
              _load();
            },
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Next',
            onPressed: () {
              setState(() {
                _focusDate = _viewMode == 'week'
                    ? _focusDate.add(const Duration(days: 7))
                    : DateTime(
                        _focusDate.year, _focusDate.month + 1, _focusDate.day);
              });
              _load();
            },
            icon: const Icon(Icons.chevron_right),
          ),
          IconButton(
            tooltip: 'Add Content',
            onPressed: () => _openItemForm(defaultDate: DateTime.now()),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      body: _isLoading
          ? const SkeletonCardList()
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppColors.light.textSecondary),
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(14),
                    children: [
                      Text(
                        DateFormat('MMMM yyyy').format(_focusDate),
                        style: TextStyle(
                          color: AppColors.light.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<int?>(
                              value: _selectedProjectId,
                              dropdownColor: AppColors.light.surface,
                              decoration: _inputDeco('Project'),
                              style: TextStyle(color: AppColors.light.textPrimary),
                              items: [
                                const DropdownMenuItem<int?>(
                                  value: null,
                                  child: Text('Semua project'),
                                ),
                                ..._projects.map(
                                  (p) => DropdownMenuItem<int?>(
                                    value: p.id,
                                    child: Text(p.name),
                                  ),
                                ),
                              ],
                              onChanged: (value) {
                                setState(() => _selectedProjectId = value);
                                _load();
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          ToggleButtons(
                            isSelected: [
                              _viewMode == 'week',
                              _viewMode == 'month'
                            ],
                            onPressed: (index) {
                              setState(() {
                                _viewMode = index == 0 ? 'week' : 'month';
                              });
                              _load();
                            },
                            selectedColor: Colors.white,
                            fillColor: const Color(0xFF2563EB),
                            color: AppColors.light.textSecondary,
                            borderRadius: BorderRadius.circular(10),
                            children: const [
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12),
                                child: Text('Week'),
                              ),
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12),
                                child: Text('Month'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          _summaryCard('Total', _total.toString(),
                              AppColors.light.textMuted),
                          const SizedBox(width: 8),
                          _summaryCard('Published', _published.toString(),
                              const Color(0xFF10B981)),
                          const SizedBox(width: 8),
                          _summaryCard('In Review', _review.toString(),
                              const Color(0xFFF59E0B)),
                          const SizedBox(width: 8),
                          _summaryCard('Scheduled', _scheduled.toString(),
                              const Color(0xFF2563EB)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _buildResponsiveCalendar(),
                    ],
                  ),
                ),
    );
  }

  Widget _buildResponsiveCalendar() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isLandscape =
            MediaQuery.of(context).orientation == Orientation.landscape;
        final isTablet = constraints.maxWidth >= 900;
        final useSevenCols = isLandscape || isTablet;
        final days = _daysInWindow();

        if (useSevenCols) {
          return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: days.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              mainAxisExtent: 210,
            ),
            itemBuilder: (context, index) =>
                _buildDayCell(days[index], compactGrid: true),
          );
        }

        return Column(
          children:
              days.map((e) => _buildDayCell(e, compactGrid: false)).toList(),
        );
      },
    );
  }

  Widget _buildDayCell(DateTime day, {required bool compactGrid}) {
    final dayItems = _itemsForDay(day);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  DateFormat('EEE, dd MMM').format(day),
                  style: TextStyle(
                    color: AppColors.light.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              InkWell(
                onTap: () => _openItemForm(defaultDate: day),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Text(
                    '+ Add',
                    style: TextStyle(
                      color: AppColors.light.info,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (dayItems.isEmpty)
            Text(
              'No content',
              style: TextStyle(color: AppColors.light.textMuted, fontSize: 12),
            )
          else
            SizedBox(
              height: compactGrid ? 150 : null,
              child: ListView.builder(
                shrinkWrap: !compactGrid,
                physics: compactGrid
                    ? const AlwaysScrollableScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                itemCount: dayItems.length,
                itemBuilder: (context, i) => _buildItemTile(dayItems[i]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildItemTile(ContentPlannerItem item) {
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: AppColors.light.surfaceAlt,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _statusColor(item.status).withOpacity(0.6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${DateFormat('HH:mm').format(item.plannedFor)} - ${item.ownerName ?? '-'}',
                  style: TextStyle(
                    color: AppColors.light.textMuted,
                    fontSize: 11,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.light.textPrimary,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: [
                    _badge(item.status, _statusColor(item.status)),
                    if ((item.channel ?? '').isNotEmpty)
                      _badge(item.channel!, const Color(0xFF0EA5E9)),
                  ],
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            color: AppColors.light.surface,
            onSelected: (value) {
              if (value == 'edit') {
                _openItemForm(item: item);
              } else if (value == 'delete') {
                _deleteItem(item);
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'edit', child: Text('Edit')),
              PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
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
        borderRadius: BorderRadius.circular(10),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF64748B)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(10),
        borderSide: const BorderSide(color: Color(0xFF2563EB), width: 1.4),
      ),
    );
  }

  Widget _buildInput({
    required TextEditingController controller,
    required String label,
    String? hint,
    int maxLines = 1,
  }) {
    return TextField(
      controller: controller,
      maxLines: maxLines,
      style: TextStyle(color: AppColors.light.textPrimary),
      decoration: _inputDeco(label).copyWith(hintText: hint),
    );
  }

  Widget _summaryCard(String label, String value, Color valueColor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: AppColors.light.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: TextStyle(color: AppColors.light.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                color: valueColor,
                fontWeight: FontWeight.w700,
                fontSize: 22,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.18),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(
        text,
        style:
            TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}
