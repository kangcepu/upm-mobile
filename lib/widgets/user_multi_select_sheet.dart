import 'dart:async';
import 'package:flutter/material.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/theme/app_theme.dart';

class UserMultiSelectSheet extends StatefulWidget {
  final String token;
  final List<User> initialSelected;
  const UserMultiSelectSheet({
    super.key,
    required this.token,
    this.initialSelected = const [],
  });

  @override
  State<UserMultiSelectSheet> createState() => _UserMultiSelectSheetState();
}

class _UserMultiSelectSheetState extends State<UserMultiSelectSheet> {
  final _api = ApiService();
  final _search = TextEditingController();
  final _selected = <int, User>{};
  Timer? _debounce;
  Future<List<User>>? _future;

  @override
  void initState() {
    super.initState();
    for (final u in widget.initialSelected) {
      _selected[u.id] = u;
    }
    _load();
    _search.addListener(_onChanged);
  }

  @override
  void dispose() {
    _search.removeListener(_onChanged);
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _onChanged() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _load);
  }

  void _load() {
    setState(() {
      _future = _api.searchUsers(query: _search.text.trim())
          .then((maps) => maps.map((m) => User.fromJson(m)).toList());
    });
  }

  void _toggle(User u, bool checked) {
    setState(() {
      if (checked) {
        _selected[u.id] = u;
      } else {
        _selected.remove(u.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header with drag indicator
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
                          'Pilih Kolaborator',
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
              
              const SizedBox(height: 20),
              
              // Search field
              TextField(
                controller: _search,
                style: TextStyle(color: AppColors.light.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Cari nama atau email…',
                  hintStyle: TextStyle(color: AppColors.light.textMuted),
                  prefixIcon: Icon(Icons.search, color: AppColors.light.textMuted),
                  filled: true,
                  fillColor: AppColors.light.surfaceAlt,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF4299E1), width: 2),
                  ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
              ),
              
              const SizedBox(height: 16),
              
              // User list
              Flexible(
                child: Container(
                  constraints: const BoxConstraints(maxHeight: 400),
                  child: FutureBuilder<List<User>>(
                    future: _future,
                    builder: (ctx, s) {
                      if (s.connectionState == ConnectionState.waiting) {
                        return Container(
                          height: 120,
                          alignment: Alignment.center,
                          child: const CircularProgressIndicator(
                            color: Color(0xFF4299E1),
                            strokeWidth: 2,
                          ),
                        );
                      }
                      
                      if (s.hasError) {
                        return Container(
                          height: 120,
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.error_outline,
                                size: 32,
                                color: Color(0xFFF56565),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Error: ${s.error}',
                                style: TextStyle(
                                  color: AppColors.light.textMuted,
                                  fontSize: 14,
                                ),
                                textAlign: TextAlign.center,
                              ),
                            ],
                          ),
                        );
                      }
                      
                      final users = s.data ?? [];
                      if (users.isEmpty) {
                        return Container(
                          height: 120,
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.people_outline,
                                size: 32,
                                color: AppColors.light.textMuted,
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Tidak ada hasil',
                                style: TextStyle(
                                  color: AppColors.light.textMuted,
                                  fontSize: 14,
                                ),
                              ),
                            ],
                          ),
                        );
                      }
                      
                      return Container(
                        decoration: BoxDecoration(
                          color: AppColors.light.surfaceAlt,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: users.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: AppColors.light.textMuted.withOpacity(0.2),
                            indent: 16,
                            endIndent: 16,
                          ),
                          itemBuilder: (_, i) {
                            final u = users[i];
                            final checked = _selected.containsKey(u.id);
                            return Material(
                              color: Colors.transparent,
                              child: InkWell(
                                onTap: () => _toggle(u, !checked),
                                borderRadius: BorderRadius.circular(8),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      // Avatar
                                      Container(
                                        width: 40,
                                        height: 40,
                                        decoration: BoxDecoration(
                                          color: _getAvatarColor(u.name),
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                        alignment: Alignment.center,
                                        child: Text(
                                          _getInitials(u.name),
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ),
                                      
                                      const SizedBox(width: 12),
                                      
                                      // User info
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              u.name,
                                              style: TextStyle(
                                                color: AppColors.light.textPrimary,
                                                fontWeight: FontWeight.w500,
                                                fontSize: 15,
                                              ),
                                            ),
                                            if (u.email.isNotEmpty) ...[
                                              const SizedBox(height: 2),
                                              Text(
                                                u.email,
                                                style: TextStyle(
                                                  color: AppColors.light.textSecondary,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      
                                      // Checkbox
                                      Container(
                                        width: 24,
                                        height: 24,
                                        decoration: BoxDecoration(
                                          color: checked
                                              ? const Color(0xFF4299E1)
                                              : Colors.transparent,
                                          border: Border.all(
                                            color: checked
                                                ? const Color(0xFF4299E1)
                                                : const Color(0xFFCBD5E0),
                                            width: 2,
                                          ),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: checked
                                            ? const Icon(
                                                Icons.check,
                                                size: 16,
                                                color: Colors.white,
                                              )
                                            : null,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ),
              
              const SizedBox(height: 20),
              
              // Save button
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.pop(context, _selected.values.toList()),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4299E1),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  icon: const Icon(Icons.check, size: 20),
                  label: Text(
                    'Simpan (${_selected.length})',
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _getInitials(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return name.isEmpty ? '?' : name.substring(0, name.length >= 2 ? 2 : 1).toUpperCase();
    }
    return (parts[0].isNotEmpty ? parts[0][0] : '?').toUpperCase() +
           (parts[1].isNotEmpty ? parts[1][0] : '').toUpperCase();
  }

  Color _getAvatarColor(String name) {
    const palette = [
      Color(0xFF4FD1C7), // teal
      Color(0xFFED8936), // orange
      Color(0xFF4299E1), // blue
      Color(0xFF48BB78), // green
      Color(0xFFF56565), // red
      Color(0xFF9F7AEA), // purple
    ];
    final h = name.codeUnits.fold<int>(0, (a, b) => (a + b) & 0x7fffffff);
    return palette[h % palette.length];
  }
}