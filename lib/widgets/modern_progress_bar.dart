import 'package:flutter/material.dart';

class ModernProgressBar extends StatelessWidget {
  final double value;                // 0..1
  final bool showPercent;            // tampilkan badge persen di kanan
  final double height;               // tinggi bar
  final EdgeInsetsGeometry margin;

  const ModernProgressBar({
    super.key,
    required this.value,
    this.showPercent = true,
    this.height = 12,
    this.margin = const EdgeInsets.only(top: 8),
  });

  Color _colorFor(double t) {
    // merah -> oranye -> hijau
    if (t < 0.33) return const Color(0xFFE53935);
    if (t < 0.66) return const Color(0xFFFFA000);
    return const Color(0xFF43A047);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bg = theme.colorScheme.onSurface.withOpacity(0.12);
    final radius = BorderRadius.circular(height);

    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, t, _) {
        final color = _colorFor(t);
        return Container(
          margin: margin,
          child: LayoutBuilder(
            builder: (ctx, c) {
              final w = c.maxWidth * t;
              return Stack(
                alignment: Alignment.centerLeft,
                children: [
                  // background
                  Container(
                    height: height,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: radius,
                    ),
                  ),
                  // fill
                  Container(
                    height: height,
                    width: w,
                    decoration: BoxDecoration(
                      borderRadius: radius,
                      gradient: LinearGradient(
                        colors: [color.withOpacity(0.9), color],
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                      ),
                    ),
                  ),
                  if (showPercent)
                    Positioned(
                      right: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surface.withOpacity(0.9),
                          borderRadius: BorderRadius.circular(999),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withOpacity(0.05),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            )
                          ],
                        ),
                        child: Text(
                          '${(t * 100).round()}%',
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: theme.colorScheme.onSurface.withOpacity(0.8),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }
}
