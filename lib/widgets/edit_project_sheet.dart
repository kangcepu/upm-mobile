import 'package:flutter/material.dart';
import 'package:html/parser.dart' show parse;
import 'package:upm/models/project_model.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/theme/app_theme.dart';
import 'package:upm/widgets/user_multi_select_sheet.dart';
import 'package:upm/utils/discard_changes.dart';

class EditProjectSheet extends StatefulWidget {
  final Project project;
  final String token;
  final Future<void> Function({
    String? name,
    String? description,
    List<int>? memberUserIds,
  }) onSave;

  const EditProjectSheet({
    super.key,
    required this.project,
    required this.token,
    required this.onSave,
  });

  @override
  State<EditProjectSheet> createState() => _EditProjectSheetState();
}

class _EditProjectSheetState extends State<EditProjectSheet> with TickerProviderStateMixin {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  
  bool _saving = false;
  List<User> _selectedUsers = [];
  bool _isLoadingUsers = false;
  bool _isDirty = false;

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
    
    // Set initial values
    _name.text = widget.project.name;
    
    // Clean HTML tags from description
    final rawDescription = widget.project.description ?? '';
    if (rawDescription.isNotEmpty) {
      // Parse HTML and extract text only
      final document = parse(rawDescription);
      _desc.text = document.body?.text ?? rawDescription;
    } else {
      _desc.text = '';
    }
    
    // Load current collaborators
    _loadCurrentCollaborators();

    _name.addListener(() => _isDirty = true);
    _desc.addListener(() => _isDirty = true);
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _loadCurrentCollaborators() async {
    debugPrint('=== LOAD COLLABORATORS DEBUG ===');
    debugPrint('Project ID: ${widget.project.id}');
    debugPrint('Project Name: ${widget.project.name}');
    debugPrint('Project users is null: ${widget.project.users == null}');
    debugPrint('Project users length: ${widget.project.users?.length ?? 0}');
    
    if (widget.project.users != null) {
      debugPrint('Users data:');
      for (var user in widget.project.users!) {
        debugPrint('  - ${user.name} (${user.email}) ID: ${user.id}');
      }
    }
    
    // Load from project.users (already fetched from API)
    if (widget.project.users != null && widget.project.users!.isNotEmpty) {
      setState(() {
        _selectedUsers = List.from(widget.project.users!);
      });
      debugPrint('✅ Loaded ${_selectedUsers.length} collaborators from project');
    } else {
      setState(() {
        _selectedUsers = [];
      });
      debugPrint('❌ No collaborators found for this project');
    }
    debugPrint('================================');
  }

  Future<void> _pickUsers() async {
    final picked = await showModalBottomSheet<List<User>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => UserMultiSelectSheet(
        token: widget.token,
        initialSelected: _selectedUsers,
      ),
    );
    
    if (picked != null) {
      setState(() {
        _selectedUsers
          ..clear()
          ..addAll(picked);
        _isDirty = true;
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    
    setState(() => _saving = true);
    
    final memberIds = _selectedUsers.map((u) => u.id).toList();
    debugPrint('=== EDIT PROJECT DEBUG ===');
    debugPrint('Project ID: ${widget.project.id}');
    debugPrint('Name: ${_name.text.trim()}');
    debugPrint('Description: ${_desc.text.trim()}');
    debugPrint('Selected users: ${_selectedUsers.map((u) => '${u.name}(${u.id})').toList()}');
    debugPrint('Member IDs: $memberIds');
    debugPrint('=========================');
    
    try {
      await widget.onSave(
        name: _name.text.trim(),
        description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
        memberUserIds: memberIds.isNotEmpty ? memberIds : null,
      );
      
      if (mounted) Navigator.pop(context, true); // Return true to indicate success
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengupdate proyek: $e'),
            backgroundColor: AppColors.light.danger,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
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
            : screenHeight * 0.85,
        decoration: BoxDecoration(
          color: AppColors.light.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.12),
              blurRadius: 20,
              offset: const Offset(0, -10),
            ),
          ],
        ),
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: _buildForm(),
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 12),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: AppColors.light.textMuted.withOpacity(0.15),
            width: 1,
          ),
        ),
      ),
      child: Column(
        children: [
          Container(
            width: 48,
            height: 5,
            decoration: BoxDecoration(
              color: AppColors.light.textMuted.withOpacity(0.4),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(height: 20),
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
                      'Edit Proyek',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.light.textPrimary,
                        letterSpacing: -0.5,
                      ),
                    ),
                    Text(
                      'Ubah detail dan kolaborator',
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
                  onTap: () => Navigator.pop(context),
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

  Widget _buildForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Project Name
            _buildLabel('Nama Proyek', required: true),
            const SizedBox(height: 8),
            TextFormField(
              controller: _name,
              style: TextStyle(color: AppColors.light.textPrimary),
              decoration: _buildInputDecoration(
                hint: 'Masukkan nama proyek',
                icon: Icons.folder_rounded,
              ),
              validator: (v) {
                if ((v ?? '').trim().isEmpty) return 'Nama proyek wajib diisi';
                return null;
              },
            ),
            
            const SizedBox(height: 24),
            
            // Project Prefix (read-only)
            _buildLabel('Kode / Prefix', required: true),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.light.surfaceAlt,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: AppColors.light.textMuted.withOpacity(0.2),
                  width: 1,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.lock_rounded,
                    color: AppColors.light.textMuted,
                    size: 20,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    widget.project.ticketPrefix ?? 'N/A',
                    style: TextStyle(
                      color: AppColors.light.textSecondary,
                      fontSize: 16,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    'Tidak dapat diubah',
                    style: TextStyle(
                      color: AppColors.light.textMuted,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Description
            _buildLabel('Deskripsi Proyek'),
            const SizedBox(height: 8),
            TextFormField(
              controller: _desc,
              style: TextStyle(color: AppColors.light.textPrimary),
              maxLines: 4,
              decoration: _buildInputDecoration(
                hint: 'Opsional: Jelaskan tujuan proyek ini...',
                icon: Icons.description_rounded,
              ),
            ),
            
            const SizedBox(height: 24),
            
            // Collaborators
            _buildLabel('Kolaborator'),
            const SizedBox(height: 8),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _pickUsers,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: AppColors.light.surfaceAlt,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _selectedUsers.isNotEmpty
                          ? const Color(0xFF4299E1).withOpacity(0.3)
                          : Colors.transparent,
                      width: 1,
                    ),
                  ),
                  child: _selectedUsers.isEmpty
                      ? Row(
                          children: [
                            Icon(
                              Icons.people_outline_rounded,
                              color: AppColors.light.textMuted,
                              size: 20,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Belum ada kolaborator',
                                style: TextStyle(
                                  color: AppColors.light.textMuted,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.add_rounded,
                              color: const Color(0xFF4299E1),
                              size: 20,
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
                                        '${_selectedUsers.length} kolaborator',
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
                                  color: AppColors.light.textMuted,
                                  size: 16,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _selectedUsers.map((user) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: AppColors.light.surface,
                                    border: Border.all(color: AppColors.light.textMuted.withOpacity(0.2)),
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
                        ),
                ),
              ),
            ),
            
            const SizedBox(height: 32),
            
            // Submit Button
            _buildSubmitButton(),
            
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildLabel(String text, {bool required = false}) {
    return Row(
      children: [
        Text(
          text,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.light.textPrimary,
            letterSpacing: -0.2,
          ),
        ),
        if (required) ...[
          const SizedBox(width: 4),
          Text(
            '*',
            style: TextStyle(
              color: AppColors.light.danger,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ],
    );
  }

  InputDecoration _buildInputDecoration({
    required String hint,
    required IconData icon,
  }) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(
        color: AppColors.light.textMuted,
        fontSize: 16,
      ),
      prefixIcon: Icon(
        icon,
        color: AppColors.light.textMuted,
        size: 20,
      ),
      filled: true,
      fillColor: AppColors.light.surfaceAlt,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: AppColors.light.textMuted.withOpacity(0.2),
          width: 1,
        ),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: const BorderSide(
          color: Color(0xFF4299E1),
          width: 2,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: AppColors.light.danger,
          width: 2,
        ),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(
          color: AppColors.light.danger,
          width: 2,
        ),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
    );
  }

  Widget _buildSubmitButton() {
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
          onTap: _saving ? null : _submit,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_saving) ...[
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
                  _saving ? 'Menyimpan...' : 'Simpan Perubahan',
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