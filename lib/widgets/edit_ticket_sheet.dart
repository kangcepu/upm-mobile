import 'package:flutter/material.dart';
import 'package:upm/models/ticket_model.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/services/auth_service.dart';
import 'package:upm/widgets/user_selector_sheet.dart';
import 'package:upm/utils/discard_changes.dart';
import 'package:upm/theme/app_theme.dart';

class EditTicketSheet extends StatefulWidget {
  final Ticket ticket;
  final Function({
    String? description,
    List<int>? responsibleUserIds,
  }) onSave;

  const EditTicketSheet({
    super.key,
    required this.ticket,
    required this.onSave,
  });

  @override
  State<EditTicketSheet> createState() => _EditTicketSheetState();
}

class _EditTicketSheetState extends State<EditTicketSheet>
    with TickerProviderStateMixin {
  final _formKey = GlobalKey<FormState>();
  final _descriptionController = TextEditingController();
  final _scrollController = ScrollController();
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;

  bool _isSaving = false;
  bool _isDirty = false;

  // State untuk responsible users
  List<int> _selectedResponsibleIds = [];
  List<User> _responsibleUsers = [];
  bool _isLoadingUsers = false;
  late final bool _hasChecklist;

  @override
  void initState() {
    super.initState();

    // Init animation
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 400),
      vsync: this,
    );
    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeOutQuart),
    );
    _animationController.forward();

    // A ticket with checklist items has one source of truth: its checklist.
    // Do not show its raw content again as a description, otherwise the same
    // tasks appear twice and saving this sheet can overwrite the checklist.
    final rawContent = widget.ticket.description ?? '';
    _hasChecklist =
        RegExp(r'^\s*\[( |x|X)\]\s*\S', multiLine: true).hasMatch(rawContent);
    _descriptionController.text = _hasChecklist ? '' : rawContent;
    _descriptionController.addListener(() => _isDirty = true);

    // Load responsible users dari ticket
    if (widget.ticket.responsibleUserIds != null &&
        widget.ticket.responsibleUserIds!.isNotEmpty) {
      _selectedResponsibleIds = List.from(widget.ticket.responsibleUserIds!);
      _loadResponsibleUserDetails();
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _scrollController.dispose();
    _animationController.dispose();
    super.dispose();
  }

  // Method untuk select responsible users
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
      await _loadResponsibleUserDetails();
    }
  }

  // Method untuk load user details
  Future<void> _loadResponsibleUserDetails() async {
    debugPrint('=== LOAD RESPONSIBLE DETAILS ===');
    debugPrint('Selected IDs: $_selectedResponsibleIds');

    if (_selectedResponsibleIds.isEmpty) {
      setState(() => _responsibleUsers = []);
      debugPrint('No IDs selected');
      return;
    }

    setState(() => _isLoadingUsers = true);

    try {
      final token = AuthService().token;
      if (token == null) {
        debugPrint('❌ No token');
        setState(() => _isLoadingUsers = false);
        return;
      }

      debugPrint('📥 Fetching users from API...');
      final allUsers = await ApiService().searchUsers(query: '');
      debugPrint('✅ Got ${allUsers.length} users');

      final matchedUsers = allUsers
          .map((m) => User.fromJson(m))
          .where((user) => _selectedResponsibleIds.contains(user.id))
          .toList();

      debugPrint('✅ Matched ${matchedUsers.length} users');
      for (var user in matchedUsers) {
        debugPrint('  - ${user.name} (ID: ${user.id})');
      }

      setState(() {
        _responsibleUsers = matchedUsers;
        _isLoadingUsers = false;
      });
    } catch (e) {
      debugPrint('❌ Error loading responsible user details: $e');
      setState(() => _isLoadingUsers = false);
    }

    debugPrint('================================');
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isSaving = true);

    try {
      await widget.onSave(
        description: _hasChecklist
            ? null
            : _descriptionController.text.trim().isNotEmpty
                ? _descriptionController.text.trim()
                : null,
        responsibleUserIds:
            _selectedResponsibleIds.isNotEmpty ? _selectedResponsibleIds : null,
      );

      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan perubahan: $e'),
            backgroundColor: const Color(0xFFF56565),
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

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
            : screenHeight * 0.75,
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
                  Icons.edit_rounded,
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
                      'Edit Tiket',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.light.textPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    Text(
                      _hasChecklist
                          ? 'Ubah penanggung jawab ticket'
                          : 'Ubah deskripsi dan penanggung jawab',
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
                  // Ticket title (read-only)
                  Row(
                    children: [
                      const Icon(Icons.label_rounded,
                          size: 16, color: Color(0xFF4299E1)),
                      const SizedBox(width: 8),
                      Text(
                        'Judul Tiket',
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
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppColors.light.surfaceAlt.withOpacity(0.5),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: AppColors.light.textPrimary.withOpacity(0.05),
                        width: 1,
                      ),
                    ),
                    child: Text(
                      widget.ticket.title,
                      style: TextStyle(
                        color: AppColors.light.textMuted,
                        fontSize: 16,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ),

                  const SizedBox(height: 24),

                  if (!_hasChecklist) ...[
                    _buildModernTextField(
                      controller: _descriptionController,
                      label: 'Deskripsi',
                      icon: Icons.description_rounded,
                      maxLines: 5,
                      hint: 'Jelaskan detail tiket ini secara singkat...',
                    ),
                    const SizedBox(height: 20),
                  ] else ...[
                    _buildChecklistOnlyNotice(),
                    const SizedBox(height: 20),
                  ],

                  // Responsible field (editable)
                  _buildModernResponsibleField(),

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

  Widget _buildChecklistOnlyNotice() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.light.surfaceAlt.withOpacity(0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF4299E1).withOpacity(0.25)),
      ),
      child: Row(
        children: [
          const Icon(Icons.checklist_rounded, color: Color(0xFF4299E1), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Ticket ini menggunakan checklist. Kelola daftar pekerjaan dari halaman detail ticket.',
              style: TextStyle(color: AppColors.light.textSecondary, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildModernTextField({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    int maxLines = 1,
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
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          ),
        ),
      ],
    );
  }

  Widget _buildModernResponsibleField() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.person_add_rounded,
                size: 16, color: Color(0xFF4299E1)),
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
                            valueColor: AlwaysStoppedAnimation<Color>(
                                Color(0xFF4299E1)),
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
                                  color:
                                      AppColors.light.textMuted.withOpacity(0.7),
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
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF4299E1)
                                        .withOpacity(0.2),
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
                                  color:
                                      AppColors.light.textMuted.withOpacity(0.7),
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
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: AppColors.light.surface
                                          .withOpacity(0.6),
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
                                            borderRadius:
                                                BorderRadius.circular(10),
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
                    Icons.save_rounded,
                    color: Colors.white,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                ],
                Text(
                  _isSaving ? 'Menyimpan...' : 'Simpan Perubahan',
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
