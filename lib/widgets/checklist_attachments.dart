import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/theme/app_theme.dart';

String _formatFileSize(num size) {
  if (size <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = size.toDouble();
  var unitIndex = 0;
  while (value >= 1024 && unitIndex < units.length - 1) {
    value /= 1024;
    unitIndex++;
  }
  return '${unitIndex == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1)} ${units[unitIndex]}';
}

/// Mobile port of upm-web's `ChecklistAttachments` — lets the user attach,
/// replace, download and delete files on a single checklist item. Mirrors
/// the server API 1:1 (upload/replace/delete/download endpoints under
/// `/tickets/{ticketId}/checklist/{itemId}/attachments`).
class ChecklistAttachments extends StatefulWidget {
  final int ticketId;
  final String? itemId;
  final List<Map<String, dynamic>> attachments;
  final ValueChanged<List<Map<String, dynamic>>> onChanged;

  const ChecklistAttachments({
    super.key,
    required this.ticketId,
    required this.itemId,
    required this.attachments,
    required this.onChanged,
  });

  @override
  State<ChecklistAttachments> createState() => _ChecklistAttachmentsState();
}

class _ChecklistAttachmentsState extends State<ChecklistAttachments> {
  final _api = ApiService();
  bool _busy = false;
  late List<Map<String, dynamic>> _attachments;

  @override
  void initState() {
    super.initState();
    _attachments = List<Map<String, dynamic>>.from(widget.attachments);
  }

  @override
  void didUpdateWidget(covariant ChecklistAttachments oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.attachments != widget.attachments) {
      _attachments = List<Map<String, dynamic>>.from(widget.attachments);
    }
  }

  void _emit() => widget.onChanged(_attachments);

  Future<void> _upload() async {
    final itemId = widget.itemId;
    if (itemId == null || _busy) return;

    final result = await FilePicker.platform.pickFiles(allowMultiple: true);
    if (result == null || result.files.isEmpty) return;

    setState(() => _busy = true);
    var uploaded = 0;
    for (final file in result.files) {
      final path = file.path;
      if (path == null) continue;
      try {
        final saved = await _api.uploadChecklistAttachment(
          ticketId: widget.ticketId,
          itemId: itemId,
          filePath: path,
        );
        setState(() => _attachments = [..._attachments, saved]);
        uploaded++;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Gagal mengunggah ${file.name}: $e'),
              backgroundColor: AppColors.light.danger,
            ),
          );
        }
      }
    }
    if (mounted) {
      setState(() => _busy = false);
      _emit();
      if (uploaded > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(uploaded > 1
                ? '$uploaded lampiran berhasil diunggah'
                : 'Lampiran berhasil diunggah'),
            backgroundColor: AppColors.light.success,
          ),
        );
      }
    }
  }

  Future<void> _replace(Map<String, dynamic> attachment) async {
    final itemId = widget.itemId;
    if (itemId == null || _busy) return;

    final result = await FilePicker.platform.pickFiles();
    final path = result?.files.single.path;
    if (path == null) return;

    setState(() => _busy = true);
    try {
      final saved = await _api.replaceChecklistAttachment(
        ticketId: widget.ticketId,
        itemId: itemId,
        attachmentId: attachment['id'].toString(),
        filePath: path,
      );
      setState(() {
        _attachments = _attachments
            .map((a) => a['id'].toString() == saved['id'].toString() ? saved : a)
            .toList();
      });
      _emit();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Lampiran berhasil diganti'),
            backgroundColor: AppColors.light.success,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengganti lampiran: $e'),
            backgroundColor: AppColors.light.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _download(Map<String, dynamic> attachment) async {
    final itemId = widget.itemId;
    if (itemId == null || _busy) return;

    setState(() => _busy = true);
    try {
      final bytes = await _api.downloadChecklistAttachment(
        ticketId: widget.ticketId,
        itemId: itemId,
        attachmentId: attachment['id'].toString(),
      );
      final dir = await getTemporaryDirectory();
      final name = (attachment['original_name'] ?? 'attachment').toString();
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      await OpenFilex.open(file.path);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengunduh lampiran: $e'),
            backgroundColor: AppColors.light.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete(Map<String, dynamic> attachment) async {
    final itemId = widget.itemId;
    if (itemId == null || _busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppColors.light.surface,
        title: const Text('Hapus lampiran?'),
        content: Text(
          'Lampiran "${attachment['original_name']}" akan dihapus permanen.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.light.danger),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      await _api.deleteChecklistAttachment(
        ticketId: widget.ticketId,
        itemId: itemId,
        attachmentId: attachment['id'].toString(),
      );
      setState(() {
        _attachments = _attachments
            .where((a) => a['id'].toString() != attachment['id'].toString())
            .toList();
      });
      _emit();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menghapus lampiran: $e'),
            backgroundColor: AppColors.light.danger,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final itemId = widget.itemId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_attachments.isNotEmpty)
          ..._attachments.map((attachment) {
            final name = (attachment['original_name'] ?? '').toString();
            final size = (attachment['size'] as num?) ?? 0;
            return Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                color: AppColors.light.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.light.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.insert_drive_file_outlined,
                      size: 16, color: AppColors.light.textMuted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 12, color: AppColors.light.textPrimary),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    _formatFileSize(size),
                    style: TextStyle(
                        fontSize: 11, color: AppColors.light.textMuted),
                  ),
                  IconButton(
                    icon: const Icon(Icons.download_outlined, size: 16),
                    visualDensity: VisualDensity.compact,
                    color: AppColors.light.textSecondary,
                    tooltip: 'Download',
                    onPressed: _busy ? null : () => _download(attachment),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh, size: 16),
                    visualDensity: VisualDensity.compact,
                    color: AppColors.light.textSecondary,
                    tooltip: 'Upload ulang',
                    onPressed: _busy ? null : () => _replace(attachment),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 16),
                    visualDensity: VisualDensity.compact,
                    color: AppColors.light.danger,
                    tooltip: 'Hapus',
                    onPressed: _busy ? null : () => _delete(attachment),
                  ),
                ],
              ),
            );
          }),
        const SizedBox(height: 6),
        OutlinedButton.icon(
          onPressed: (itemId == null || _busy) ? null : _upload,
          icon: const Icon(Icons.attach_file, size: 14),
          label: Text(_busy ? 'Mengunggah...' : 'Tambah lampiran'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            textStyle: const TextStyle(fontSize: 12),
          ),
        ),
        if (itemId == null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Sinkronkan ticket terlebih dahulu untuk menambah lampiran.',
              style: TextStyle(fontSize: 11, color: AppColors.light.textMuted),
            ),
          ),
      ],
    );
  }
}
