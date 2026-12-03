import 'package:flutter/material.dart';
import 'package:upm/models/user_model.dart';
import 'package:upm/screens/force_password_screen.dart';
import 'package:upm/screens/login_screen.dart';
import 'package:upm/screens/project_list_screen.dart';
import 'package:upm/services/auth_service.dart';
import 'package:upm/services/storage_service.dart';

class AuthCheckScreen extends StatefulWidget {
  const AuthCheckScreen({super.key});

  @override
  State<AuthCheckScreen> createState() => _AuthCheckScreenState();
}

class _AuthCheckScreenState extends State<AuthCheckScreen> {
  final StorageService _storage = StorageService();
  final AuthService _auth = AuthService();

  @override
  void initState() {
    super.initState();
    _route();
  }

  Future<void> _route() async {
    try {
      final String? token = await _storage.readToken();
      final User? user = await _storage.readUserData();

      if (!mounted) return;

      if (token != null && token.isNotEmpty) {
        // ===============================================================
        // ==== PERUBAHAN UTAMA ADA DI BLOK 'IF' INI =======================
        // ===============================================================

        // 1. Pastikan data 'user' juga ada, tidak hanya token.
        //    Ini penting untuk mendapatkan userId.
        if (user != null) {
          // Set state login di AuthService (ini praktik yang bagus)
          await _auth.login(user, token);
          if (!mounted) return;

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
        } else {
          // Jika karena suatu alasan aneh token ada tapi data user tidak ada,
          // paksa user untuk login ulang agar data kembali sinkron.
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => const LoginScreen()),
          );
        }
      } else {
        // Jika tidak ada token, jelas harus ke halaman login.
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const LoginScreen()),
        );
      }
    } catch (_) {
      // Jika terjadi error apapun saat membaca storage, fallback ke login.
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Tampilan loading sementara proses pengecekan berjalan
    return const Scaffold(
      body: Center(child: CircularProgressIndicator()),
    );
  }
}
