import 'package:flutter/material.dart';
import 'package:upm/theme/app_theme.dart';

/// A pulsing placeholder block used while list content is loading, so the
/// layout doesn't jump between "loading" and "loaded" the way a centered
/// spinner does.
class SkeletonBox extends StatefulWidget {
  final double? width;
  final double height;
  final BorderRadius borderRadius;

  const SkeletonBox({
    super.key,
    this.width,
    this.height = 16,
    this.borderRadius = const BorderRadius.all(Radius.circular(6)),
  });

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _opacity = Tween<double>(begin: 0.35, end: 0.7).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _opacity,
      builder: (context, _) => Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: AppColors.light.textMuted.withOpacity(_opacity.value * 0.25),
          borderRadius: widget.borderRadius,
        ),
      ),
    );
  }
}

/// Skeleton shaped like [ProjectCardDark] / [TicketCard], for use while a
/// list is loading instead of a centered [CircularProgressIndicator].
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: AppColors.light.surface,
      elevation: 0,
      margin: const EdgeInsets.symmetric(vertical: 6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SkeletonBox(
                  width: 40,
                  height: 40,
                  borderRadius: BorderRadius.all(Radius.circular(10)),
                ),
                const SizedBox(width: 12),
                Expanded(child: SkeletonBox(height: 16, width: MediaQuery.of(context).size.width * 0.4)),
              ],
            ),
            const SizedBox(height: 12),
            const SkeletonBox(height: 12, width: 160),
            const SizedBox(height: 12),
            const SkeletonBox(height: 6),
          ],
        ),
      ),
    );
  }
}

/// A scrollable list of [SkeletonCard]s, matching the padding used by the
/// real list views (`SliverList`/`ListView` at 16px page padding, 8px gaps).
class SkeletonCardList extends StatelessWidget {
  final int count;

  const SkeletonCardList({super.key, this.count = 5});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: count,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, __) => const SkeletonCard(),
    );
  }
}
