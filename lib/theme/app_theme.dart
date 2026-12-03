import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens for the palette that is actually shipping across the app
/// (dark slate surfaces + status colors), formalized as a [ThemeExtension]
/// so screens can read `Theme.of(context).extension<AppColors>()!` instead
/// of re-declaring the same hex values.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color success;
  final Color warning;
  final Color danger;
  final Color info;
  final Color conflict;
  final Color border;
  final Color accent;

  const AppColors({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.success,
    required this.warning,
    required this.danger,
    required this.info,
    required this.conflict,
    required this.border,
    required this.accent,
  });

  static const dark = AppColors(
    background: Color(0xFF1A202C),
    surface: Color(0xFF4A5568),
    surfaceAlt: Color(0xFF2D3748),
    textPrimary: Colors.white,
    textSecondary: Color(0xFFCBD5E0),
    textMuted: Color(0xFFA0AEC0),
    success: Color(0xFF48BB78),
    warning: Color(0xFFED8936),
    danger: Color(0xFFF56565),
    info: Color(0xFF4299E1),
    conflict: Color(0xFFECC94B),
    border: Color(0xFF4A5568),
    accent: Color(0xFF7B7FE8),
  );

  /// Modern-SaaS palette (Linear/Notion/Asana-style): flat surfaces, a
  /// hairline border instead of shadows, and a single restrained accent
  /// (indigo) used only for primary actions / active states — everything
  /// else leans on neutral grays so status colors stay the loudest thing
  /// on screen.
  static const light = AppColors(
    background: Color(0xFFFAFAFB),
    surface: Colors.white,
    surfaceAlt: Color(0xFFF4F5F7),
    textPrimary: Color(0xFF1A1B25),
    textSecondary: Color(0xFF53576B),
    textMuted: Color(0xFF8A8F9E),
    success: Color(0xFF2F9E6E),
    warning: Color(0xFFC2740A),
    danger: Color(0xFFD64545),
    info: Color(0xFF3182CE),
    conflict: Color(0xFFBD8B00),
    border: Color(0xFFE4E5EA),
    accent: Color(0xFF5E6AD2),
  );

  @override
  AppColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? success,
    Color? warning,
    Color? danger,
    Color? info,
    Color? conflict,
    Color? border,
    Color? accent,
  }) {
    return AppColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      info: info ?? this.info,
      conflict: conflict ?? this.conflict,
      border: border ?? this.border,
      accent: accent ?? this.accent,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textMuted: Color.lerp(textMuted, other.textMuted, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      info: Color.lerp(info, other.info, t)!,
      conflict: Color.lerp(conflict, other.conflict, t)!,
      border: Color.lerp(border, other.border, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
    );
  }
}

/// Convenience accessor: `context.colors.surface`.
extension AppColorsContext on BuildContext {
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

/// Flat, individually-const copies of [AppColors.light]'s fields.
///
/// Field access on a const [AppColors] instance (e.g. `AppColors.light.surface`)
/// is not itself a compile-time constant in Dart, so it can't be used inside a
/// `const Text(...)`/`const TextStyle(...)`/etc. Use these instead wherever a
/// light-theme color is needed in a const context.
class LightColors {
  LightColors._();
  static const background = Color(0xFFFAFAFB);
  static const surface = Colors.white;
  static const surfaceAlt = Color(0xFFF4F5F7);
  static const textPrimary = Color(0xFF1A1B25);
  static const textSecondary = Color(0xFF53576B);
  static const textMuted = Color(0xFF8A8F9E);
  static const success = Color(0xFF2F9E6E);
  static const warning = Color(0xFFC2740A);
  static const danger = Color(0xFFD64545);
  static const info = Color(0xFF3182CE);
  static const conflict = Color(0xFFBD8B00);
  static const border = Color(0xFFE4E5EA);
  static const accent = Color(0xFF5E6AD2);
}

/// Spacing scale used consistently instead of ad hoc [EdgeInsets] values.
class AppSpacing {
  AppSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Corner-radius scale used consistently across cards, sheets and chips.
class AppRadius {
  AppRadius._();
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 12;
  static const double xl = 16;
  static const double xxl = 20;
}

ThemeData buildAppTheme() {
  const colors = AppColors.light;
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: colors.background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: colors.accent,
      brightness: Brightness.light,
      primary: colors.accent,
      surface: colors.surface,
      error: colors.danger,
    ),
  );

  final textTheme = GoogleFonts.interTextTheme(base.textTheme).apply(
    bodyColor: colors.textPrimary,
    displayColor: colors.textPrimary,
  );

  return base.copyWith(
    extensions: const [colors],
    textTheme: textTheme,
    splashFactory: NoSplash.splashFactory,
    highlightColor: colors.accent.withValues(alpha: 0.06),
    appBarTheme: AppBarTheme(
      backgroundColor: colors.background,
      foregroundColor: colors.textPrimary,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w600,
        fontSize: 17,
        letterSpacing: -0.2,
        color: colors.textPrimary,
      ),
      iconTheme: IconThemeData(color: colors.textSecondary),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: colors.border, width: 1),
      ),
    ),
    dividerTheme: DividerThemeData(
      color: colors.border,
      thickness: 1,
      space: 1,
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: colors.accent,
      foregroundColor: Colors.white,
      elevation: 0,
      highlightElevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: colors.accent,
        foregroundColor: Colors.white,
        elevation: 0,
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg, vertical: AppSpacing.md),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.textPrimary,
        side: BorderSide(color: colors.border),
        padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg, vertical: AppSpacing.md),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: colors.accent,
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.surfaceAlt,
      selectedColor: colors.accent.withValues(alpha: 0.12),
      labelStyle: TextStyle(color: colors.textSecondary, fontSize: 12, fontWeight: FontWeight.w600),
      side: BorderSide(color: colors.border),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.xxl),
      ),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: 2),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surfaceAlt,
      hintStyle: TextStyle(color: colors.textMuted),
      contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg, vertical: AppSpacing.md),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(color: colors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(color: colors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
        borderSide: BorderSide(color: colors.accent, width: 1.5),
      ),
    ),
    bottomAppBarTheme: BottomAppBarThemeData(
      color: colors.surface,
      elevation: 0,
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: colors.surface,
      elevation: 4,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.md),
        side: BorderSide(color: colors.border),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: colors.textPrimary,
      contentTextStyle: const TextStyle(color: Colors.white),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.lg),
        side: BorderSide(color: colors.border),
      ),
    ),
  );
}
