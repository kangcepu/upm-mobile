// lib/widgets/responsive_bottom_sheet.dart
import 'package:flutter/material.dart';
import 'package:upm/theme/app_theme.dart';

class ResponsiveBottomSheet extends StatelessWidget {
  final Widget child;
  final String title;
  final bool showCloseButton;
  final VoidCallback? onClose;
  final EdgeInsets? padding;
  final double? maxHeightRatio; // 0.0 to 1.0, default 0.95
  final bool resizeToAvoidBottomInset;

  const ResponsiveBottomSheet({
    super.key,
    required this.child,
    required this.title,
    this.showCloseButton = true,
    this.onClose,
    this.padding,
    this.maxHeightRatio = 0.95,
    this.resizeToAvoidBottomInset = true,
  });

  @override
  Widget build(BuildContext context) {
    final screenHeight = MediaQuery.of(context).size.height;
    final screenWidth = MediaQuery.of(context).size.width;
    final keyboardHeight = MediaQuery.of(context).viewInsets.bottom;
    final safeAreaTop = MediaQuery.of(context).padding.top;
    
    // Calculate available height
    final availableHeight = resizeToAvoidBottomInset 
        ? screenHeight - keyboardHeight - safeAreaTop
        : screenHeight - safeAreaTop;
    
    final maxSheetHeight = availableHeight * (maxHeightRatio ?? 0.95);
    
    // Responsive padding based on screen size
    final horizontalPadding = screenWidth > 600 ? 32.0 : 20.0;
    final verticalPadding = screenHeight < 700 ? 16.0 : 20.0;
    
    final effectivePadding = padding ?? EdgeInsets.symmetric(
      horizontal: horizontalPadding,
      vertical: verticalPadding,
    );

    return Container(
      constraints: BoxConstraints(
        maxHeight: maxSheetHeight,
        minHeight: 200,
        maxWidth: screenWidth > 600 ? 600 : double.infinity, // Max width for tablets
      ),
      decoration: BoxDecoration(
        color: AppColors.light.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Fixed header
            Container(
              padding: EdgeInsets.fromLTRB(
                effectivePadding.left,
                16,
                effectivePadding.right,
                0,
              ),
              child: Column(
                children: [
                  // Drag handle
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppColors.light.textMuted.withOpacity(0.4),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  
                  const SizedBox(height: 16),
                  
                  // Title and close button
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: TextStyle(
                            fontSize: screenHeight < 700 ? 18 : 20,
                            fontWeight: FontWeight.w700,
                            color: AppColors.light.textPrimary,
                          ),
                        ),
                      ),
                      if (showCloseButton)
                        IconButton(
                          onPressed: onClose ?? () => Navigator.of(context).pop(),
                          icon: Icon(Icons.close, color: AppColors.light.textMuted),
                          visualDensity: VisualDensity.compact,
                        ),
                    ],
                  ),
                ],
              ),
            ),
            
            // Scrollable content
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  effectivePadding.left,
                  16,
                  effectivePadding.right,
                  resizeToAvoidBottomInset && keyboardHeight > 0 
                      ? 16 
                      : effectivePadding.bottom,
                ),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// Extension for easier usage
extension ShowResponsiveBottomSheet on BuildContext {
  Future<T?> showResponsiveBottomSheet<T>({
    required Widget child,
    required String title,
    bool showCloseButton = true,
    VoidCallback? onClose,
    EdgeInsets? padding,
    double? maxHeightRatio,
    bool resizeToAvoidBottomInset = true,
    bool isScrollControlled = true,
    bool isDismissible = true,
    bool enableDrag = true,
  }) {
    return showModalBottomSheet<T>(
      context: this,
      isScrollControlled: isScrollControlled,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (context) => ResponsiveBottomSheet(
        title: title,
        showCloseButton: showCloseButton,
        onClose: onClose,
        padding: padding,
        maxHeightRatio: maxHeightRatio,
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        child: child,
      ),
    );
  }
}