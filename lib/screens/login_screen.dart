import 'dart:async';
import 'package:flutter/material.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/services/auth_service.dart';
import 'package:upm/screens/force_password_screen.dart';
import 'package:upm/services/storage_service.dart';
import 'package:upm/screens/project_list_screen.dart';
import 'package:upm/services/sync_service.dart';
import 'package:upm/utils/error_handler.dart';
import 'package:upm/services/deadline_notification_service.dart';
import 'package:upm/services/notification_scheduler.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _apiService = ApiService();
  final _storageService = StorageService();
  final _authService = AuthService();

  bool _isLoading = false;
  String? _errorMessage;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _login() async {
    final loginIdentifier = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (loginIdentifier.isEmpty) {
      setState(() {
        _errorMessage = 'Harap isi username/email.';
      });
      return;
    }

    if (password.isEmpty && loginIdentifier.contains('@')) {
      setState(() {
        _errorMessage =
            'Untuk login pertama atau setelah reset password kosong, gunakan username atau NIK, bukan email.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final res = await _apiService.login(
        loginIdentifier,
        password,
      );
      final String token = res['token'];
      final User user = res['user'];

      // ✅ PENTING: Login via AuthService (ini akan set user ID ke database)
      await _authService.login(user, token);
      await _storageService.writeToken(token);
      await _storageService.writeUserData(user);

      await _storageService.saveUserInfo(
        userId: user.id,
        email: user.email,
        role: user.role,
        name: user.name,
      );

      // ✅ UPDATE: Sync menggunakan SyncService yang baru
      try {
        debugPrint('🔄 Starting post-login sync...');
        final syncService = SyncService.instance;
        if (await syncService.isOnline()) {
          unawaited(syncService.syncAll(force: true));
          debugPrint('✅ Post-login sync triggered in background');
        }
      } catch (e) {
        debugPrint('⚠️ Post-login sync failed: $e');
      }

      // Initialize notifications
      try {
        debugPrint('🔔 Requesting notification permission...');
        final notificationService = DeadlineNotificationService();
        final hasPermission = await notificationService.requestPermission();

        if (hasPermission) {
          debugPrint('✅ Notification permission granted');
          debugPrint('📅 Scheduling deadline reminders...');
          await NotificationScheduler().scheduleAllReminders();
          debugPrint('✅ All reminders scheduled successfully');
        } else {
          debugPrint('⚠️ Notification permission denied');
        }
      } catch (e) {
        debugPrint('⚠️ Failed to setup notifications: $e');
      }

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            user.mustChangePassword
                ? 'Login berhasil. Buat password baru untuk lanjut.'
                : 'Login berhasil!',
          ),
          backgroundColor: const Color(0xFF48BB78),
          duration: const Duration(seconds: 2),
        ),
      );

      if (user.mustChangePassword) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => ForcePasswordScreen(
              token: token,
              user: user,
            ),
          ),
        );
      } else {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => ProjectListScreen(
              token: token,
              userId: user.id,
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('❌ Login error: $e');

      if (mounted) {
        final errorMsg = e.toString().replaceAll('Exception: ', '');
        if (_shouldShowInlineError(errorMsg)) {
          setState(() => _errorMessage = _parseErrorMessage(errorMsg));
        } else {
          ErrorHandler.handleLoginError(context, errorMsg);
        }
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  bool _shouldShowInlineError(String error) {
    final lowerError = error.toLowerCase();
    return lowerError.contains('invalid') ||
        lowerError.contains('wrong') ||
        lowerError.contains('incorrect') ||
        lowerError.contains('unauthorized') ||
        lowerError.contains('credentials');
  }

  String _parseErrorMessage(String error) {
    final lowerError = error.toLowerCase();

    if (lowerError.contains('invalid credentials') ||
        lowerError.contains('unauthorized') ||
        lowerError.contains('wrong password')) {
      return 'Email atau password salah.';
    }

    if (lowerError.contains('user not found') ||
        lowerError.contains('account not found')) {
      return 'Akun tidak ditemukan.';
    }

    if (lowerError.contains('network') || lowerError.contains('connection')) {
      return 'Koneksi internet bermasalah.';
    }

    return 'Login gagal. Coba lagi.';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [Color(0xFF6D5B97), Color(0xFFE58D67)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
          ),
          Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24.0),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 24.0, vertical: 40.0),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Image.asset('assets/logo.png', width: 120),
                        const SizedBox(height: 40),
                        TextField(
                          controller: _emailController,
                          decoration: InputDecoration(
                            hintText: 'Username / NIK',
                            filled: true,
                            fillColor: Colors.white,
                            helperText:
                                'Login pertama/reset password kosong: pakai username atau NIK',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                          ),
                          keyboardType: TextInputType.text,
                        ),
                        const SizedBox(height: 20),
                        TextField(
                          controller: _passwordController,
                          obscureText: true,
                          decoration: InputDecoration(
                            hintText: 'Password',
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide.none,
                            ),
                            helperText: 'Kosongkan jika ini login pertama',
                          ),
                          onSubmitted: (_) => _login(),
                        ),
                        if (_errorMessage != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 16.0),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.red.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                    color: Colors.red.withValues(alpha: 0.3)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.error_outline,
                                      color: Colors.white, size: 16),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _errorMessage!,
                                      style:
                                          const TextStyle(color: Colors.white),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        const SizedBox(height: 30),
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton(
                            onPressed: _isLoading ? null : _login,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFC62828),
                              disabledBackgroundColor:
                                  const Color(0xFFC62828).withValues(alpha: 0.6),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10)),
                              elevation: 2,
                            ),
                            child: _isLoading
                                ? const Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 20,
                                        height: 20,
                                        child: CircularProgressIndicator(
                                          color: Colors.white,
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Text(
                                        'Masuk...',
                                        style: TextStyle(
                                            fontSize: 16, color: Colors.white),
                                      ),
                                    ],
                                  )
                                : const Text(
                                    'Login',
                                    style: TextStyle(
                                        fontSize: 18,
                                        color: Colors.white,
                                        fontWeight: FontWeight.w600),
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: 20.0),
              child: Text('Copyright © 2025. All rights reserved.',
                  style: TextStyle(color: Colors.white70, fontSize: 12)),
            ),
          ),
        ],
      ),
    );
  }
}
