import 'package:flutter/material.dart';

class ProjectStatusChip extends StatelessWidget {
  final String label;      // "SELESAI" / "BERJALAN" / dst.
  final Color color;       // warna utama chip (teks gelap terang auto)
  const ProjectStatusChip({super.key, required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    final on = color.computeLuminance() > 0.5 ? Colors.black87 : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: on.withOpacity(0.9),
        ),
      ),
    );
  }
}
