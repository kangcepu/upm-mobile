import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/screens/login_screen.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/services/auth_service.dart';
import 'package:upm/services/storage_service.dart';
import 'package:upm/theme/app_theme.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _auth = AuthService();
  final _storage = StorageService();
  final _api = ApiService();
  final _imagePicker = ImagePicker();

  bool _isUploadingAvatar = false;
  Map<String, dynamic>? _employeeData;

  User? get _currentUser => _auth.currentUser;

  @override
  void initState() {
    super.initState();
    _loadEmployeeData();
  }

  @override
  void dispose() {
    super.dispose();
  }

  String _pickIdentifier(User? user) {
    if (user == null) return '';
    final employeeCode = (user.employeeCode ?? '').trim();
    if (employeeCode.isNotEmpty) return employeeCode;
    final email = user.email.trim();
    if (email.isNotEmpty) return email;
    return (user.username ?? '').trim();
  }

  Future<void> _loadEmployeeData() async {
    final user = _currentUser;
    final identifier = _pickIdentifier(user);
    if (user == null || identifier.isEmpty) return;

    try {
      final employee = await _api.lookupEmployee(identifier);
      if (!mounted) return;
      setState(() {
        _employeeData = employee;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _employeeData = null;
      });
    }
  }

  Future<void> _persistUser(User user) async {
    _auth.currentUser = user;
    await _storage.writeUserData(user);
    await _storage.saveUserInfo(
      userId: user.id,
      email: user.email,
      role: user.role,
      name: user.name,
    );
  }

  Future<void> _handleLogout() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.light.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text('Logout', style: TextStyle(color: AppColors.light.textPrimary)),
        content: Text(
          'Apakah kamu yakin ingin logout?',
          style: TextStyle(color: AppColors.light.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(
              'Batal',
              style: TextStyle(color: AppColors.light.textMuted),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF56565),
              foregroundColor: Colors.white,
            ),
            child: const Text('Logout'),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      await _auth.logout();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (route) => false,
      );
    }
  }

  String _displayValue(String? value) {
    final normalized = (value ?? '').trim();
    return normalized.isEmpty ? '-' : normalized;
  }

  String get _displayFullName {
    return _displayValue(
      _employeeData?['fullname']?.toString() ??
          _currentUser?.employeeFullname ??
          _currentUser?.name,
    );
  }

  String get _displayEmployeeCode {
    return _displayValue(
      _employeeData?['employeecode']?.toString() ?? _currentUser?.employeeCode,
    );
  }

  String get _displayEmail {
    return _displayValue(
      _employeeData?['email']?.toString() ?? _currentUser?.email,
    );
  }

  String get _displayMobilePhone {
    return _displayValue(
      _employeeData?['mobilephone']?.toString() ?? _currentUser?.phoneNumber,
    );
  }

  String? get _avatarUrl {
    return _api.resolveBackendUrl(_currentUser?.avatarUrl);
  }

  String _initials(String value) {
    final parts = value
        .split(RegExp(r'\s+'))
        .where((element) => element.trim().isNotEmpty)
        .take(2)
        .toList();
    if (parts.isEmpty) return 'U';
    return parts.map((part) => part[0].toUpperCase()).join();
  }

  Future<void> _openChangePasswordScreen() async {
    final currentUser = _currentUser;
    if (currentUser == null) return;

    final updated = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _ChangePasswordScreen(
          api: _api,
          currentUser: currentUser,
          onPasswordChanged: () async {
            if (currentUser.mustChangePassword) {
              await _persistUser(
                currentUser.copyWith(mustChangePassword: false),
              );
            }
          },
        ),
      ),
    );

    if (updated == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Password berhasil diubah'),
          backgroundColor: Color(0xFF48BB78),
        ),
      );
      setState(() {});
    }
  }

  Future<void> _pickAndUploadAvatar(ImageSource source) async {
    try {
      final photo = await _imagePicker.pickImage(
        source: source,
        imageQuality: 85,
        maxWidth: 1400,
        maxHeight: 1400,
      );
      if (photo == null) return;

      setState(() {
        _isUploadingAvatar = true;
      });

      final payload = await _api.updateMyAvatar(imagePath: photo.path);
      final currentUser = _currentUser;
      final updatedUser = User.fromApiJson({
        ...?currentUser?.toJson(),
        ...payload,
      });
      await _persistUser(updatedUser);

      if (!mounted) return;
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Foto profile berhasil diperbarui'),
          backgroundColor: Color(0xFF48BB78),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.toString().replaceAll('Exception: ', ''),
          ),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingAvatar = false;
        });
      }
    }
  }

  Future<void> _showChangePhotoSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.light.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Ganti foto profile',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: AppColors.light.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Pilih sumber foto yang ingin digunakan.',
                  style: TextStyle(
                    fontSize: 13,
                    color: AppColors.light.textMuted,
                  ),
                ),
                const SizedBox(height: 20),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.photo_library_outlined,
                    color: AppColors.light.textPrimary,
                  ),
                  title: Text(
                    'Ambil dari galeri',
                    style: TextStyle(color: AppColors.light.textPrimary),
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    _pickAndUploadAvatar(ImageSource.gallery);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.photo_camera_outlined,
                    color: AppColors.light.textPrimary,
                  ),
                  title: Text(
                    'Foto dari kamera',
                    style: TextStyle(color: AppColors.light.textPrimary),
                  ),
                  onTap: () {
                    Navigator.of(context).pop();
                    _pickAndUploadAvatar(ImageSource.camera);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showProfilePhotoViewer() async {
    final avatarUrl = _avatarUrl;
    await showDialog<void>(
      context: context,
      builder: (context) {
        return Dialog(
          backgroundColor: AppColors.light.surface,
          insetPadding: const EdgeInsets.all(20),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Foto Profile',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: AppColors.light.textPrimary,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close, color: AppColors.light.textPrimary),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 360),
                    color: AppColors.light.surfaceAlt,
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: avatarUrl != null
                          ? InteractiveViewer(
                              minScale: 1,
                              maxScale: 4,
                              child: Image.network(
                                avatarUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, __, ___) =>
                                    _buildAvatarFallback(size: 120),
                              ),
                            )
                          : Center(
                              child: _buildAvatarFallback(size: 120),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildSection({
    required String title,
    String? subtitle,
    required List<Widget> children,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: AppColors.light.textPrimary,
            ),
          ),
          if (subtitle != null && subtitle.trim().isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 14,
                color: AppColors.light.textMuted,
              ),
            ),
            const SizedBox(height: 24),
          ] else
            const SizedBox(height: 20),
          ...children,
        ],
      ),
    );
  }

  Widget _buildCompactInfoTile({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.light.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.light.textMuted.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.light.surface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.light.textSecondary, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppColors.light.textMuted,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.light.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarFallback({double size = 56}) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.light.info,
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: Text(
        _initials(_displayFullName == '-' ? 'User' : _displayFullName),
        style: TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: size * 0.32,
        ),
      ),
    );
  }

  Widget _buildProfileAvatar({double radius = 28}) {
    final avatarUrl = _avatarUrl;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        GestureDetector(
          onTap: avatarUrl != null ? _showProfilePhotoViewer : null,
          child: CircleAvatar(
            radius: radius,
            backgroundColor: AppColors.light.info,
            backgroundImage: avatarUrl != null ? NetworkImage(avatarUrl) : null,
            child: avatarUrl == null
                ? Text(
                    _initials(
                      _displayFullName == '-' ? 'User' : _displayFullName,
                    ),
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: radius * 0.55,
                    ),
                  )
                : null,
          ),
        ),
        Positioned(
          right: -2,
          bottom: -2,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _isUploadingAvatar ? null : _showChangePhotoSheet,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: const Color(0xFF4299E1),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: AppColors.light.surface,
                    width: 2,
                  ),
                ),
                child: Icon(
                  avatarUrl == null
                      ? Icons.add_a_photo_outlined
                      : Icons.edit_outlined,
                  size: 14,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
        if (_isUploadingAvatar)
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black45,
                borderRadius: BorderRadius.circular(radius),
              ),
              child: const Center(
                child: SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ));

    return Scaffold(
      backgroundColor: AppColors.light.background,
      appBar: AppBar(
        backgroundColor: AppColors.light.surface,
        foregroundColor: AppColors.light.textPrimary,
        title: const Text(
          'Profile',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        actions: [
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: AppColors.light.textMuted),
            color: AppColors.light.surface,
            onSelected: (value) {
              if (value == 'logout') {
                _handleLogout();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'logout',
                child: Row(
                  children: [
                    const Icon(Icons.logout, color: Color(0xFFF56565)),
                    const SizedBox(width: 8),
                    Text('Logout', style: TextStyle(color: AppColors.light.textPrimary)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _buildProfileAvatar(),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _displayFullName,
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w600,
                          color: AppColors.light.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _displayEmail,
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.light.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            _buildSection(
              title: 'Personal info',
              children: [
                _buildCompactInfoTile(
                  icon: Icons.badge_outlined,
                  label: 'NIK',
                  value: _displayEmployeeCode,
                ),
                const SizedBox(height: 12),
                _buildCompactInfoTile(
                  icon: Icons.email_outlined,
                  label: 'Email',
                  value: _displayEmail,
                ),
                const SizedBox(height: 12),
                _buildCompactInfoTile(
                  icon: Icons.phone_outlined,
                  label: 'Mobile phone',
                  value: _displayMobilePhone,
                ),
              ],
            ),
            const SizedBox(height: 24),
            _buildSection(
              title: 'Security',
              children: [
                if (_currentUser?.mustChangePassword ?? false)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.light.warning.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Kamu wajib membuat password baru sebelum lanjut menggunakan akun ini.',
                      style: TextStyle(
                        color: AppColors.light.textPrimary,
                        height: 1.4,
                      ),
                    ),
                  ),
                if (_currentUser?.mustChangePassword ?? false)
                  const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _openChangePasswordScreen,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.light.info,
                      side: const BorderSide(color: Color(0xFF4299E1)),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.lock_outline),
                    label: Text(
                      _currentUser?.mustChangePassword ?? false
                          ? 'Buat password baru'
                          : 'Ganti password',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 80),
          ],
        ),
      ),
    );
  }
}

class _ChangePasswordScreen extends StatefulWidget {
  const _ChangePasswordScreen({
    required this.api,
    required this.currentUser,
    required this.onPasswordChanged,
  });

  final ApiService api;
  final User currentUser;
  final Future<void> Function() onPasswordChanged;

  @override
  State<_ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<_ChangePasswordScreen> {
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _isUpdatingPassword = false;
  bool _obscureCurrentPassword = true;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;

  bool get _mustChangePassword => widget.currentUser.mustChangePassword;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  InputDecoration _inputDecoration({String? hintText, Widget? suffixIcon}) {
    return InputDecoration(
      hintText: hintText,
      hintStyle: TextStyle(color: AppColors.light.textMuted),
      filled: true,
      fillColor: AppColors.light.surfaceAlt,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.light.textMuted.withValues(alpha: 0.3)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: AppColors.light.textMuted.withValues(alpha: 0.3)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFF4299E1)),
      ),
      contentPadding: const EdgeInsets.all(16),
      suffixIcon: suffixIcon,
    );
  }

  void _showError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: const Color(0xFFF56565),
      ),
    );
  }

  Future<void> _submit() async {
    final newPassword = _newPasswordController.text;
    final confirmPassword = _confirmPasswordController.text;
    final currentPassword = _currentPasswordController.text;

    if (!_mustChangePassword && currentPassword.trim().isEmpty) {
      _showError('Password saat ini wajib diisi');
      return;
    }

    if (newPassword.isEmpty || confirmPassword.isEmpty) {
      _showError('Password baru dan konfirmasi tidak boleh kosong');
      return;
    }

    if (newPassword.length < 8) {
      _showError('Password minimal 8 karakter');
      return;
    }

    if (newPassword != confirmPassword) {
      _showError('Password baru dan konfirmasi tidak sama');
      return;
    }

    setState(() {
      _isUpdatingPassword = true;
    });

    try {
      await widget.api.updateMyPassword(
        currentPassword: _mustChangePassword ? null : currentPassword,
        password: newPassword,
        passwordConfirmation: confirmPassword,
      );
      await widget.onPasswordChanged();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      _showError(e.toString().replaceAll('Exception: ', ''));
    } finally {
      if (mounted) {
        setState(() {
          _isUpdatingPassword = false;
        });
      }
    }
  }

  Widget _buildPasswordField({
    required String label,
    required TextEditingController controller,
    required bool obscureText,
    required VoidCallback onToggle,
    ValueChanged<String>? onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: AppColors.light.textPrimary,
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          onChanged: onChanged,
          style: TextStyle(color: AppColors.light.textPrimary),
          obscureText: obscureText,
          decoration: _inputDecoration(
            suffixIcon: IconButton(
              icon: Icon(
                obscureText ? Icons.visibility : Icons.visibility_off,
                color: AppColors.light.textMuted,
              ),
              onPressed: onToggle,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final mismatch =
        _newPasswordController.text.isNotEmpty &&
        _confirmPasswordController.text.isNotEmpty &&
        _newPasswordController.text != _confirmPasswordController.text;

    return Scaffold(
      backgroundColor: AppColors.light.background,
      appBar: AppBar(
        backgroundColor: AppColors.light.surface,
        foregroundColor: AppColors.light.textPrimary,
        title: const Text(
          'Ganti Password',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.light.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Perbarui password akun',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: AppColors.light.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _mustChangePassword
                          ? 'Buat password baru minimal 8 karakter untuk melanjutkan.'
                          : 'Masukkan password saat ini lalu buat password baru minimal 8 karakter.',
                      style: TextStyle(
                        fontSize: 14,
                        color: AppColors.light.textMuted,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (!_mustChangePassword) ...[
                      _buildPasswordField(
                        label: 'Password saat ini',
                        controller: _currentPasswordController,
                        obscureText: _obscureCurrentPassword,
                        onToggle: () {
                          setState(() {
                            _obscureCurrentPassword = !_obscureCurrentPassword;
                          });
                        },
                      ),
                      const SizedBox(height: 16),
                    ],
                    _buildPasswordField(
                      label: 'Password baru',
                      controller: _newPasswordController,
                      obscureText: _obscureNewPassword,
                      onToggle: () {
                        setState(() {
                          _obscureNewPassword = !_obscureNewPassword;
                        });
                      },
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 16),
                    _buildPasswordField(
                      label: 'Konfirmasi password baru',
                      controller: _confirmPasswordController,
                      obscureText: _obscureConfirmPassword,
                      onToggle: () {
                        setState(() {
                          _obscureConfirmPassword = !_obscureConfirmPassword;
                        });
                      },
                      onChanged: (_) => setState(() {}),
                    ),
                    if (mismatch) ...[
                      const SizedBox(height: 8),
                      const Text(
                        'Konfirmasi password belum sama.',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFFF56565),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isUpdatingPassword ? null : _submit,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF4299E1),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    elevation: 0,
                  ),
                  child: _isUpdatingPassword
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Text(
                          'Simpan password baru',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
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
}
