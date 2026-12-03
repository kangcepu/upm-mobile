import 'package:flutter/material.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/theme/app_theme.dart';
import 'package:upm/widgets/user_multi_select_sheet.dart';
import 'package:upm/utils/discard_changes.dart';

class AddProjectSheet extends StatefulWidget {
  final String ownerName;
  final String token;
  final Future<void> Function({
    required String name,
    required String prefix,
    String? description,
    List<int>? memberUserIds,
  }) onSave;

  const AddProjectSheet({
    super.key,
    required this.ownerName,
    required this.token,
    required this.onSave,
  });

  @override
  State<AddProjectSheet> createState() => _AddProjectSheetState();
}

class _AddProjectSheetState extends State<AddProjectSheet> {
  final _name = TextEditingController();
  final _prefix = TextEditingController();
  final _desc = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;

  final List<User> _selectedUsers = [];

  @override
  void dispose() {
    _name.dispose();
    _prefix.dispose();
    _desc.dispose();
    super.dispose();
  }

  String? _validatePrefix(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return 'Prefix wajib diisi';
    if (t.length < 2 || t.length > 6) return '2–6 karakter';
    final ok = RegExp(r'^[A-Z0-9]+$').hasMatch(t);
    if (!ok) return 'Hanya A–Z / 0–9';
    return null;
  }

  Future<void> _pickUsers() async {
    final picked = await showModalBottomSheet<List<User>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.light.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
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
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
  setState(() => _saving = true);
  
  final memberIds = _selectedUsers.map((u) => u.id).toList();
  debugPrint('=== ADD PROJECT SHEET DEBUG ===');
  debugPrint('Name: ${_name.text.trim()}');
  debugPrint('Prefix: ${_prefix.text.trim()}');
  debugPrint('Selected users: ${_selectedUsers.map((u) => '${u.name}(${u.id})').toList()}');
  debugPrint('Member IDs yang akan dikirim: $memberIds');
  debugPrint('==============================');
  
  try {
    await widget.onSave(
      name: _name.text.trim(),
      prefix: _prefix.text.trim().toUpperCase(),
      description: _desc.text.trim().isEmpty ? null : _desc.text.trim(),
      memberUserIds: memberIds,
    );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal membuat proyek: $e'),
            backgroundColor: AppColors.light.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  bool get _isDirty =>
      _name.text.trim().isNotEmpty ||
      _prefix.text.trim().isNotEmpty ||
      _desc.text.trim().isNotEmpty ||
      _selectedUsers.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return UnsavedChangesGuard(
      isDirty: _isDirty,
      child: Container(
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            left: 20, right: 20, top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Column(
                    children: [
                      Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppColors.light.textMuted.withOpacity(0.4),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Buat Proyek',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: AppColors.light.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(Icons.close, color: AppColors.light.textMuted),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ],
                  ),
                  
                  const SizedBox(height: 24),
                  
                  _buildTextField(
                    controller: _name,
                    label: 'Nama Proyek',
                    isRequired: true,
                    validator: (v) {
                      if (v == null || v.trim().isEmpty) return 'Nama proyek wajib diisi';
                      if (v.trim().length < 3) return 'Minimal 3 karakter';
                      return null;
                    },
                  ),
                  
                  const SizedBox(height: 16),
                  
                  _buildTextField(
                    controller: _prefix,
                    label: 'Kode / Prefix',
                    isRequired: true,
                    hint: 'Mis. UPM',
                    textCapitalization: TextCapitalization.characters,
                    validator: _validatePrefix,
                  ),
                  
                  const SizedBox(height: 16),
                  
                  _buildReadonlyField(
                    label: 'Project Owner',
                    value: widget.ownerName,
                  ),
                  
                  const SizedBox(height: 16),
                  
                  Row(
                    children: [
                      Expanded(
                        child: _buildReadonlyField(
                          label: 'Project Status',
                          value: 'Dimulai',
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: _buildReadonlyField(
                          label: 'Project Type',
                          value: 'Kanban',
                        ),
                      ),
                    ],
                  ),
                  
                  const SizedBox(height: 16),
                  
                  _buildReadonlyField(
                    label: 'Statuses Configuration',
                    value: 'Default',
                  ),
                  
                  const SizedBox(height: 16),
                  
                  _buildTextField(
                    controller: _desc,
                    label: 'Deskripsi Proyek',
                    maxLines: 3,
                  ),
                  
                  const SizedBox(height: 24),

                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Kolaborator',
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.light.textPrimary,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _pickUsers,
                        icon: const Icon(Icons.person_add_alt_1, color: Color(0xFF4299E1)),
                        label: const Text(
                          'Pilih',
                          style: TextStyle(color: Color(0xFF4299E1)),
                        ),
                      ),
                    ],
                  ),
                  
                  const SizedBox(height: 8),
                  
                  if (_selectedUsers.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.light.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.light.textMuted.withOpacity(0.25)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.people_outline, color: AppColors.light.textMuted, size: 20),
                          const SizedBox(width: 12),
                          Text(
                            'Belum ada kolaborator',
                            style: TextStyle(color: AppColors.light.textMuted),
                          ),
                        ],
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.light.surfaceAlt,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppColors.light.textMuted.withOpacity(0.25)),
                      ),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: _selectedUsers.map((u) => Chip(
                          label: Text(
                            u.name,
                            style: TextStyle(color: AppColors.light.textPrimary, fontSize: 12),
                          ),
                          deleteIcon: Icon(Icons.close, size: 16, color: AppColors.light.textMuted),
                          onDeleted: () => setState(() => _selectedUsers.removeWhere((x) => x.id == u.id)),
                          backgroundColor: AppColors.light.surface,
                          side: BorderSide(color: AppColors.light.textMuted.withOpacity(0.3)),
                        )).toList(),
                      ),
                    ),

                  const SizedBox(height: 32),
                  
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _saving ? null : _submit,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF4299E1),
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: const Color(0xFF4299E1).withOpacity(0.5),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                      icon: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : const Icon(Icons.add, size: 20),
                      label: Text(
                        _saving ? 'Membuat...' : 'Buat Proyek',
                        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                      ),
                    ),
                  ),
                  
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    bool isRequired = false,
    String? hint,
    TextCapitalization textCapitalization = TextCapitalization.none,
    String? Function(String?)? validator,
    int maxLines = 1,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          text: TextSpan(
            text: label,
            style: TextStyle(
              color: AppColors.light.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
            children: isRequired ? [
              TextSpan(
                text: ' *',
                style: TextStyle(color: AppColors.light.danger),
              ),
            ] : null,
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          controller: controller,
          textCapitalization: textCapitalization,
          maxLines: maxLines,
          style: TextStyle(color: AppColors.light.textPrimary),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(color: AppColors.light.textMuted),
            filled: true,
            fillColor: AppColors.light.surfaceAlt,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: AppColors.light.textMuted.withOpacity(0.25)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: AppColors.light.textMuted.withOpacity(0.25)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFF4299E1), width: 2),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: BorderSide(color: AppColors.light.danger),
            ),
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          validator: validator,
        ),
      ],
    );
  }

  Widget _buildReadonlyField({
    required String label,
    required String value,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: AppColors.light.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppColors.light.surfaceAlt.withOpacity(0.6),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: AppColors.light.textMuted.withOpacity(0.25)),
          ),
          child: Text(
            value,
            style: TextStyle(
              color: AppColors.light.textMuted,
              fontSize: 16,
            ),
          ),
        ),
      ],
    );
  }
}