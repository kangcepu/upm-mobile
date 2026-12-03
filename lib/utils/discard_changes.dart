import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:upm/theme/app_theme.dart';

/// Asks the user to confirm discarding unsaved form input. Returns true if
/// they chose to discard.
Future<bool> confirmDiscardChanges(BuildContext context) async {
  HapticFeedback.lightImpact();
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.light.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      title: Text(
        'Buang perubahan?',
        style: TextStyle(color: AppColors.light.textPrimary, fontWeight: FontWeight.w600),
      ),
      content: Text(
        'Perubahan yang belum disimpan akan hilang.',
        style: TextStyle(color: AppColors.light.textSecondary),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: Text('Lanjut Isi', style: TextStyle(color: AppColors.light.textSecondary)),
        ),
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Buang', style: TextStyle(color: Color(0xFFF56565))),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Wraps a form sheet so that closing it while [isDirty] is true (back
/// gesture, system back, close button, or tapping the modal barrier) prompts
/// for confirmation instead of silently discarding input.
class UnsavedChangesGuard extends StatelessWidget {
  final bool isDirty;
  final Widget child;

  const UnsavedChangesGuard({
    super.key,
    required this.isDirty,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !isDirty,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final discard = await confirmDiscardChanges(context);
        if (discard && context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: child,
    );
  }
}
