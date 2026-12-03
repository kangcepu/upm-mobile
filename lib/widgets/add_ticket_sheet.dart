import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:datetime_picker_formfield/datetime_picker_formfield.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/services/auth_service.dart';
import 'package:upm/widgets/user_selector_sheet.dart';
import 'package:upm/utils/discard_changes.dart';
import 'package:upm/theme/app_theme.dart';

class AddTicketSheet extends StatefulWidget {
  final int projectId; 
  final Function({
    required String title,
    String? description,
    required String priority,
    required String type,
    DateTime? deadline,
    List<int>? responsibleUserIds, // ✅ TAMBAH INI
  }) onSave;

  const AddTicketSheet({
    super.key,
    required this.projectId,   
    required this.onSave,
  });

  @override
  State<AddTicketSheet> createState() => _AddTicketSheetState();
}

class _AddTicketSheetState extends State<AddTicketSheet> with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _scrollController = ScrollController();
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  
  String _selectedPriority = 'Normal';
  String _selectedType = 'Task';
  DateTime? _selectedDateTime;
  bool _isSaving = false;
  bool _isDirty = false;

  final List<Map<String, dynamic>> _checklistItems = [];
  
  // ✅ TAMBAH: State untuk responsible users
  List<int> _selectedResponsibleIds = [];
  List<User> _responsibleUsers = [];
  bool _isLoadingUsers = false;

  final format = DateFormat("EEEE, d MMMM yyyy"); // ✅ Date only, no time

  @override
  void initState() {
    super.initState();
    
    // ✅ Set default deadline to H+3 at end of day (23:59:59)
    final futureDate = DateTime.now().add(const Duration(days: 3));
    _selectedDateTime = DateTime(futureDate.year, futureDate.month, futureDate.day, 23, 59, 59);
    
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutQuart),
    );
    _animationController.forward();

    _titleController.addListener(() => _isDirty = true);
    _descriptionController.addListener(() => _isDirty = true);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _descriptionController.dispose();
    _scrollController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  // ✅ TAMBAH: Method untuk select responsible users
  Future<void> _selectResponsibleUsers() async {
    final result = await showModalBottomSheet<List<int>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => UserSelectorSheet(
        selectedUserIds: _selectedResponsibleIds,
        title: 'Ticket Responsible',
      ),
    );

    if (result != null) {
      setState(() {
        _selectedResponsibleIds = result;
        _isDirty = true;
      });
      // Load user details untuk display
      await _loadResponsibleUserDetails();
    }
  }

  // ✅ TAMBAH: Method untuk load user details
  Future<void> _loadResponsibleUserDetails() async {
    if (_selectedResponsibleIds.isEmpty) {
      setState(() => _responsibleUsers = []);
      return;
    }

    setState(() => _isLoadingUsers = true);

    try {
      final token = AuthService().token;
      if (token == null) {
        setState(() => _isLoadingUsers = false);
        return;
      }

      final allUsers = await ApiService().searchUsers(query: '');
      setState(() {
        _responsibleUsers = allUsers
            .map((m) => User.fromJson(m))
            .where((user) => _selectedResponsibleIds.contains(user.id))
            .toList();
        _isLoadingUsers = false;
      });
    } catch (e) {
      debugPrint('Error loading responsible user details: $e');
      setState(() => _isLoadingUsers = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    
    // ✅ Validate deadline is required
    if (_selectedDateTime == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Deadline wajib diisi!'),
          backgroundColor: Color(0xFFF56565),
        ),
      );
      return;
    }
    
    setState(() => _isSaving = true);
    
    try {
      final composedContent = _composeTicketContent(
        description: _descriptionController.text,
        checklistItems: _checklistItems,
      );

      await widget.onSave(
        title: _titleController.text.trim(),
        description: composedContent,
        priority: _selectedPriority,
        type: _selectedType,
        deadline: _selectedDateTime,
        responsibleUserIds: _selectedResponsibleIds.isNotEmpty ? _selectedResponsibleIds : null, // ✅ TAMBAH INI
      );
      
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan tiket: $e'),
            backgroundColor: const Color(0xFFF56565),
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String? _composeTicketContent({
    required String description,
    required List<Map<String, dynamic>> checklistItems,
  }) {
    final checklistLines = checklistItems
        .map((e) {
          final text = (e['text'] ?? '').toString().trim();
          if (text.isEmpty) return null;
          final checked = e['checked'] == true;
          return '${checked ? '[x]' : '[ ]'} $text';
        })
        .whereType<String>()
        .toList();

    final descLines = description
        .split(RegExp(r'\r\n|\n|\r'))
        .map((e) => e.trimRight())
        .where((e) => e.trim().isNotEmpty)
        .toList();

    final lines = <String>[...checklistLines, ...descLines];
    if (lines.isEmpty) return null;
    return lines.join('\n');
  }

  Future<void> _addChecklistItemDialog() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.light.surface,
        title: Text(
          'Tambah Checklist',
          style: TextStyle(color: AppColors.light.textPrimary),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: TextStyle(color: AppColors.light.textPrimary),
          decoration: InputDecoration(
            hintText: 'Contoh: Buat endpoint API',
            hintStyle: TextStyle(color: AppColors.light.textMuted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(controller.text),
            child: const Text('Tambah'),
          ),
        ],
      ),
    );

    final text = value?.trim() ?? '';
    if (text.isEmpty) return;

    setState(() {
      _checklistItems.add({'checked': false, 'text': text});
      _isDirty = true;
    });
  }

  Widget _buildChecklistSection() {
    final total = _checklistItems.length;
    final done = _checklistItems.where((e) => e['checked'] == true).length;
    final progress = total == 0 ? 0.0 : done / total;
    const accent = Color(0xFF4299E1);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.light.surface.withOpacity(0.6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.light.textPrimary.withOpacity(0.06)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.checklist_rtl, color: AppColors.light.textPrimary),
              const SizedBox(width: 8),
              Text(
                'Checklist Pekerjaan',
                style: TextStyle(
                  color: AppColors.light.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _isSaving ? null : _addChecklistItemDialog,
                style: TextButton.styleFrom(
                  foregroundColor: accent,
                  textStyle: const TextStyle(fontWeight: FontWeight.w700),
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Tambah'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            borderRadius: BorderRadius.circular(999),
            color: const Color(0xFF48BB78),
            backgroundColor: AppColors.light.surfaceAlt,
          ),
          const SizedBox(height: 6),
          Text(
            '$done / $total selesai',
            style: TextStyle(color: AppColors.light.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 10),
          if (_checklistItems.isEmpty)
            const Text(
              'Opsional. Tap Tambah untuk isi checklist saat buat tiket.',
              style: TextStyle(
                color: Color(0xFFE2E8F0),
                fontSize: 13,
                height: 1.25,
                fontWeight: FontWeight.w500,
              ),
            )
          else
            ..._checklistItems.asMap().entries.map((entry) {
              final index = entry.key;
              final item = entry.value;
              final checked = item['checked'] == true;
              final text = (item['text'] ?? '').toString();
              return InkWell(
                onTap: _isSaving
                    ? null
                    : () => setState(() {
                          _checklistItems[index] = {
                            'checked': !checked,
                            'text': text,
                          };
                        }),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(
                        checked
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        color: checked
                            ? const Color(0xFF48BB78)
                            : AppColors.light.textMuted,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          text,
                          style: TextStyle(
                            color: checked
                                ? AppColors.light.textMuted
                                : AppColors.light.textPrimary,
                            decoration:
                                checked ? TextDecoration.lineThrough : null,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _isSaving
                            ? null
                            : () => setState(() {
                                  _checklistItems.removeAt(index);
                                }),
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: AppColors.light.textMuted,
                        ),
                        tooltip: 'Hapus',
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Color _getPriorityColor(String priority) {
    switch (priority.toLowerCase()) {
      case 'high':
        return const Color(0xFFF56565);
      case 'low':
        return const Color(0xFF4299E1);
      case 'normal':
      default:
        return const Color(0xFFED8936);
    }
  }

  IconData _getTypeIcon(String type) {
    switch (type.toLowerCase()) {
      case 'bug':
        return Icons.bug_report_rounded;
      case 'evolution':
        return Icons.auto_awesome_rounded;
      case 'task':
      default:
        return Icons.assignment_rounded;
    }
  }

  // ✅ TAMBAH: Helper untuk avatar color
  Color _getAvatarColor(String name) {
    final colors = [
      const Color(0xFFF56565), // Red
      const Color(0xFFED8936), // Orange
      const Color(0xFF48BB78), // Green
      const Color(0xFF4299E1), // Blue
      const Color(0xFF9F7AEA), // Purple
      const Color(0xFFED64A6), // Pink
    ];
    final index = name.codeUnitAt(0) % colors.length;
    return colors[index];
  }

  // ✅ TAMBAH: Helper untuk initials
  String _getInitials(String name) {
    final parts = name.trim().split(' ');
    if (parts.length >= 2) {
      return '${parts[0][0]}${parts[1][0]}'.toUpperCase();
    }
    return name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;
    final screenHeight = MediaQuery.of(context).size.height;
    final safeAreaTop = MediaQuery.of(context).padding.top;
    
    return UnsavedChangesGuard(
      isDirty: _isDirty,
      child: FadeTransition(
      opacity: _fadeAnimation,
      child: Container(
        height: keyboardHeight > 0
            ? screenHeight - keyboardHeight - safeAreaTop - 20
            : screenHeight * 0.9,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              AppColors.light.surface,
              AppColors.light.surface.withOpacity(0.95),
            ],
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.3),
              blurRadius: 20,
              offset: const Offset(0, -10),
            ),
          ],
        ),
        child: Column(
          children: [
            _buildModernHeader(),
            Expanded(
              child: _buildScrollableContent(),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildModernHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: AppColors.light.textPrimary.withOpacity(0.1),
            width: 1,
          ),
        ),
      ),
      child: Column(
        children: [
          // Modern drag handle
          Container(
            width: 48,
            height: 5,
            decoration: BoxDecoration(
              color: AppColors.light.textPrimary.withOpacity(0.4),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          
          const SizedBox(height: 20),
          
          // Header row
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF4299E1).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.add_task_rounded,
                  color: Color(0xFF4299E1),
                  size: 24,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Buat Tiket Baru',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.light.textPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    Text(
                      'Tambahkan task, bug, atau feature baru',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.light.textMuted,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => Navigator.of(context).pop(),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.close_rounded,
                      color: AppColors.light.textMuted,
                      size: 20,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildScrollableContent() {
    return CustomScrollView(
      controller: _scrollController,
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(24),
          sliver: SliverToBoxAdapter(
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildModernTextField(
                    controller: _titleController,
                    label: 'Judul Tiket',
                    icon: Icons.title_rounded,
                    isRequired: true,
                    validator: (value) => value == null || value.trim().isEmpty 
                        ? 'Judul wajib diisi' 
                        : null,
                  ),
                  
                  const SizedBox(height: 20),
                  
                  _buildModernTextField(
                    controller: _descriptionController,
                    label: 'Deskripsi',
                    icon: Icons.description_rounded,
                    maxLines: 3,
                    hint: 'Jelaskan detail tiket ini secara singkat...',
                  ),
                  
                  const SizedBox(height: 20),
                  
                  _buildModernDateTimeField(),
                  
                  const SizedBox(height: 20),

                  _buildChecklistSection(),

                  const SizedBox(height: 20),
                  
                  // ✅ TAMBAH: Responsible field
                  _buildModernResponsibleField(),
                  
                  const SizedBox(height: 20),
                  
                  Row(
                    children: [
                      Expanded(child: _buildModernPriorityDropdown()),
                      const SizedBox(width: 16),
                      Expanded(child: _buildModernTypeDropdown()),
                    ],
                  ),
                  
                  const SizedBox(height: 32),
                  
                  _buildModernSubmitButton(),
                  
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildModernTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    bool isRequired = false,
    String? hint,
    int maxLines = 1,
    String? Function(String?)? validator,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: const Color(0xFF4299E1)),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: AppColors.light.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
            if (isRequired) ...[
              const SizedBox(width: 4),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFF56565).withOpacity(0.2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: const Text(
                  'Wajib',
                  style: TextStyle(
                    color: Color(0xFFF56565),
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: controller,
          maxLines: maxLines,
          style: TextStyle(
            color: AppColors.light.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w400,
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              color: AppColors.light.textMuted.withOpacity(0.7),
              fontSize: 16,
            ),
            filled: true,
            fillColor: AppColors.light.surfaceAlt.withOpacity(0.8),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFF4299E1), width: 2),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFF56565), width: 2),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFFF56565), width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            errorStyle: const TextStyle(
              color: Color(0xFFF56565),
              fontWeight: FontWeight.w500,
            ),
          ),
          validator: validator,
        ),
      ],
    );
  }

  Widget _buildModernDateTimeField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.schedule_rounded, size: 16, color: Color(0xFF4299E1)),
            const SizedBox(width: 8),
            Text(
              'Deadline',
              style: TextStyle(
                color: AppColors.light.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFF56565).withOpacity(0.2),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'Wajib',
                style: TextStyle(
                  color: Color(0xFFF56565),
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DateTimeField(
          format: format,
          initialValue: _selectedDateTime, // ✅ Show default value (H+3)
          style: TextStyle(color: AppColors.light.textPrimary, fontSize: 16),
          decoration: InputDecoration(
            hintText: 'Pilih tanggal deadline...', // ✅ Updated hint
            hintStyle: TextStyle(
              color: AppColors.light.textMuted.withOpacity(0.7),
              fontSize: 16,
            ),
            suffixIcon: Container(
              margin: const EdgeInsets.all(8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF4299E1).withOpacity(0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.calendar_today_rounded,
                color: Color(0xFF4299E1),
                size: 16,
              ),
            ),
            filled: true,
            fillColor: AppColors.light.surfaceAlt.withOpacity(0.8),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFF4299E1), width: 2),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: _selectedDateTime == null 
                  ? const BorderSide(color: Color(0xFFF56565), width: 1.5)
                  : BorderSide.none,
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          ),
          onChanged: (date) => setState(() {
            _selectedDateTime = date;
            _isDirty = true;
          }),
          onShowPicker: (context, currentValue) async {
            final date = await showDatePicker(
              context: context,
              firstDate: DateTime.now(),
              initialDate: currentValue ?? DateTime.now(),
              lastDate: DateTime(2100),
              builder: (context, child) {
                return Theme(
                  data: Theme.of(context).copyWith(
                    colorScheme: ColorScheme.light(
                      primary: const Color(0xFF4299E1),
                      surface: AppColors.light.surface,
                      background: AppColors.light.surfaceAlt,
                    ),
                  ),
                  child: child!,
                );
              },
            );
            
            // ✅ Set time to end of day (23:59:59)
            if (date != null) {
              return DateTime(date.year, date.month, date.day, 23, 59, 59);
            }
            
            return currentValue;
          },
        ),
      ],
    );
  }

  // ✅ TAMBAH: Widget untuk responsible field
  Widget _buildModernResponsibleField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.person_add_rounded, size: 16, color: Color(0xFF4299E1)),
            const SizedBox(width: 8),
            Text(
              'Ticket Responsible',
              style: TextStyle(
                color: AppColors.light.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFFED8936).withOpacity(0.2),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Text(
                'Opsional',
                style: TextStyle(
                  color: Color(0xFFED8936),
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _isLoadingUsers ? null : _selectResponsibleUsers,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.light.surfaceAlt.withOpacity(0.8),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: _selectedResponsibleIds.isNotEmpty
                      ? const Color(0xFF4299E1).withOpacity(0.3)
                      : Colors.transparent,
                  width: 1,
                ),
              ),
              child: _isLoadingUsers
                  ? Row(
                      children: [
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFF4299E1)),
                          ),
                        ),
                        SizedBox(width: 12),
                        Text(
                          'Memuat users...',
                          style: TextStyle(
                            color: AppColors.light.textMuted,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    )
                  : _selectedResponsibleIds.isEmpty
                      ? Row(
                          children: [
                            Icon(
                              Icons.people_outline_rounded,
                              color: AppColors.light.textMuted.withOpacity(0.7),
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Pilih user yang bertanggung jawab...',
                                style: TextStyle(
                                  color: AppColors.light.textMuted.withOpacity(0.7),
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.arrow_forward_ios_rounded,
                              color: AppColors.light.textMuted.withOpacity(0.5),
                              size: 16,
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF4299E1).withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.people_rounded,
                                        color: Color(0xFF4299E1),
                                        size: 14,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '${_selectedResponsibleIds.length} user dipilih',
                                        style: const TextStyle(
                                          color: Color(0xFF4299E1),
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Spacer(),
                                Icon(
                                  Icons.edit_rounded,
                                  color: AppColors.light.textMuted.withOpacity(0.7),
                                  size: 16,
                                ),
                              ],
                            ),
                            if (_responsibleUsers.isNotEmpty) ...[
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: _responsibleUsers.map((user) {
                                  return Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: AppColors.light.surface.withOpacity(0.6),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Container(
                                          width: 20,
                                          height: 20,
                                          decoration: BoxDecoration(
                                            color: _getAvatarColor(user.name),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Center(
                                            child: Text(
                                              _getInitials(user.name),
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          user.name,
                                          style: TextStyle(
                                            color: AppColors.light.textPrimary,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
                            ],
                          ],
                        ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildModernPriorityDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.flag_rounded, size: 16, color: Color(0xFF4299E1)),
            const SizedBox(width: 8),
            Text(
              'Prioritas',
              style: TextStyle(
                color: AppColors.light.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _selectedPriority,
          style: TextStyle(color: AppColors.light.textPrimary, fontSize: 16),
          decoration: InputDecoration(
            filled: true,
            fillColor: AppColors.light.surfaceAlt.withOpacity(0.8),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFF4299E1), width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          ),
          dropdownColor: AppColors.light.surfaceAlt,
          items: ['Low', 'Normal', 'High'].map((String value) {
            return DropdownMenuItem<String>(
              value: value,
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: _getPriorityColor(value),
                      borderRadius: BorderRadius.circular(6),
                      boxShadow: [
                        BoxShadow(
                          color: _getPriorityColor(value).withOpacity(0.3),
                          blurRadius: 4,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    value,
                    style: TextStyle(
                      color: AppColors.light.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: (newValue) => setState(() {
            _selectedPriority = newValue!;
            _isDirty = true;
          }),
        ),
      ],
    );
  }

  Widget _buildModernTypeDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.category_rounded, size: 16, color: Color(0xFF4299E1)),
            const SizedBox(width: 8),
            Text(
              'Tipe',
              style: TextStyle(
                color: AppColors.light.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          value: _selectedType,
          style: TextStyle(color: AppColors.light.textPrimary, fontSize: 16),
          decoration: InputDecoration(
            filled: true,
            fillColor: AppColors.light.surfaceAlt.withOpacity(0.8),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFF4299E1), width: 2),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          ),
          dropdownColor: AppColors.light.surfaceAlt,
          items: ['Task', 'Bug', 'Evolution'].map((String value) {
            return DropdownMenuItem<String>(
              value: value,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF4299E1).withOpacity(0.2),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      _getTypeIcon(value),
                      size: 14,
                      color: const Color(0xFF4299E1),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    value,
                    style: TextStyle(
                      color: AppColors.light.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: (newValue) => setState(() {
            _selectedType = newValue!;
            _isDirty = true;
          }),
        ),
      ],
    );
  }

  Widget _buildModernSubmitButton() {
    return Container(
      width: double.infinity,
      height: 56,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF4299E1), Color(0xFF3182CE)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF4299E1).withOpacity(0.3),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _isSaving ? null : _submit,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isSaving) ...[
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  ),
                  const SizedBox(width: 12),
                ] else ...[
                  const Icon(
                    Icons.add_task_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                ],
                Text(
                  _isSaving ? 'Menyimpan Tiket...' : 'Buat Tiket',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                    letterSpacing: -0.3,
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
