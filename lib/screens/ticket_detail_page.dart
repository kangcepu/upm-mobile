import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:html/parser.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';
import 'package:upm/models/ticket_model.dart';
import 'package:upm/models/project_model.dart';
import 'package:upm/services/api_service.dart';
import 'package:upm/services/auth_service.dart';
import 'package:upm/services/sync_service.dart';
import 'package:upm/services/database_helper.dart'; // âœ… CORRECT: services not helpers!
import 'package:upm/widgets/ticket_detail_sheet.dart';
import 'package:upm/widgets/loading_overlay.dart';
import 'package:upm/widgets/edit_ticket_sheet.dart';
import 'package:upm/utils/permissions.dart';
import 'package:upm/utils/status_colors.dart';
import 'package:upm/utils/checklist_filtering.dart';
import 'package:upm/widgets/checklist_attachments.dart';
import 'package:upm/theme/app_theme.dart';

class TicketDetailPage extends StatefulWidget {
  final int ticketId;
  final int? serverTicketId;
  final String ticketTitle;
  final String token;

  const TicketDetailPage({
    super.key,
    required this.ticketId,
    this.serverTicketId,
    required this.ticketTitle,
    required this.token,
  });

  @override
  State<TicketDetailPage> createState() => _TicketDetailPageState();
}

class _TicketDetailPageState extends State<TicketDetailPage> {
  final _api = ApiService();
  final _auth = AuthService();
  final _syncService = SyncService();
  final _dbHelper = DatabaseHelper.instance; // âœ… Use singleton
  final _commentController = TextEditingController();
  final _scrollController = ScrollController();
  final _imagePicker = ImagePicker();

  Future<Ticket>? _ticketDetailsFuture;
  Ticket? _currentTicket;
  bool _isAddingComment = false;
  File? _selectedImage;

  String? _currentUserEmail;
  List<Comment>? _cachedComments;
  bool _isRefreshing = false;
  DateTime? _lastRefreshTime;
  List<Map<String, dynamic>> _checklistItems = [];
  List<String> _checklistNotes = [];
  bool _checklistLoading = false;
  bool _checklistSaving = false;
  Set<ChecklistCompletion> _checklistCompletionFilter = {};
  ChecklistDateRange _checklistDateRange = ChecklistDateRange.empty;
  ChecklistSort _checklistSort = ChecklistSort.createdAsc;

  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    return int.tryParse(value.toString());
  }

  bool _sameMoment(DateTime? a, DateTime? b) {
    if (a == null || b == null) return a == b;
    return a.toUtc().millisecondsSinceEpoch == b.toUtc().millisecondsSinceEpoch;
  }

  Map<String, dynamic> _normalizeTicketPayload(Map<String, dynamic> raw) {
    final nested = raw['ticket'];
    if (nested is Map) {
      final merged = Map<String, dynamic>.from(nested);
      raw.forEach((k, v) {
        if (!merged.containsKey(k)) merged[k] = v;
      });
      return merged;
    }
    return raw;
  }

  List<Map<String, dynamic>> _extractCommentMaps(dynamic raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    if (raw is Map) {
      final candidates = [
        raw['data'],
        raw['comments'],
        raw['items'],
        raw['results'],
      ];
      for (final c in candidates) {
        final parsed = _extractCommentMaps(c);
        if (parsed.isNotEmpty) return parsed;
      }
    }
    return const [];
  }

  bool _isPaginationLinkMap(Map<String, dynamic> map) {
    if (map.isEmpty) return false;
    final keys = map.keys.map((k) => k.toString()).toSet();
    const allowed = {'url', 'label', 'active'};
    return keys.every(allowed.contains) && keys.contains('label');
  }

  List<Map<String, dynamic>> _sanitizeCommentMaps(
    List<Map<String, dynamic>> maps,
  ) {
    return maps.where((m) {
      if (_isPaginationLinkMap(m)) return false;

      final content = (m['content'] ?? '').toString().trim();
      final imagePath = (m['image_path'] ?? '').toString().trim();
      final id = _asInt(m['id']);

      // Keep normal comments and image-only comments.
      return content.isNotEmpty || imagePath.isNotEmpty || id != null;
    }).toList(growable: false);
  }

  Future<List<Comment>> _loadCommentsFromLocal({
    required int localTicketId,
    int? serverTicketId,
  }) async {
    final db = await _dbHelper.database;
    final loggedUserId =
        _auth.currentUser?.id ?? await _dbHelper.getCurrentUserId();

    // Legacy self-heal: move comments that were saved with server ticket id
    // into current local ticket id, but only if that numeric id is not an
    // existing local ticket (to avoid stealing comments from another ticket).
    if (loggedUserId != null &&
        serverTicketId != null &&
        serverTicketId != localTicketId) {
      final collidedLocalTicket = await db.query(
        'tickets',
        columns: ['id'],
        where: 'id = ? AND logged_user_id = ?',
        whereArgs: [serverTicketId, loggedUserId],
        limit: 1,
      );

      if (collidedLocalTicket.isEmpty) {
        final moved = await db.update(
          'comments',
          {'ticket_id': localTicketId},
          where: 'ticket_id = ? AND logged_user_id = ?',
          whereArgs: [serverTicketId, loggedUserId],
        );
        if (moved > 0) {
          debugPrint(
            'INFO Re-linked $moved legacy comment(s) from ticket_id=$serverTicketId to local ticket_id=$localTicketId',
          );
        }
      }
    }

    final rows = await db.query(
      'comments',
      where: 'ticket_id = ?',
      whereArgs: [localTicketId],
      orderBy: 'created_at ASC',
    );

    final invalidIds = <int>[];
    final comments = <Comment>[];
    for (final row in rows) {
      final c = Comment.fromDatabase(row);
      final hasPayload = c.content.trim().isNotEmpty ||
          (c.imagePath?.trim().isNotEmpty ?? false) ||
          (c.localImagePath?.trim().isNotEmpty ?? false);

      if (!hasPayload) {
        final id = row['id'];
        if (id is int) invalidIds.add(id);
        continue;
      }
      comments.add(c);
    }

    if (invalidIds.isNotEmpty) {
      final placeholders = List.filled(invalidIds.length, '?').join(',');
      await db.delete(
        'comments',
        where: 'id IN ($placeholders)',
        whereArgs: invalidIds,
      );
      debugPrint(
          'INFO Removed ${invalidIds.length} invalid local comment row(s)');
    }

    debugPrint(
      'Loaded ${comments.length} local comments for ticket local=$localTicketId server=$serverTicketId',
    );
    return comments;
  }

  Future<void> _cacheCommentsToLocal({
    required List<Map<String, dynamic>> apiComments,
    required int localTicketId,
    required int loggedUserId,
  }) async {
    if (apiComments.isEmpty) return;
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      for (final raw in apiComments) {
        final model = Comment.fromApiJson(raw, loggedUserId).copyWith(
          ticketId: localTicketId,
        );

        final hasText = model.content.trim().isNotEmpty;
        final hasImage = (model.imagePath?.trim().isNotEmpty ?? false) ||
            (model.localImagePath?.trim().isNotEmpty ?? false);
        if (!hasText && !hasImage) {
          continue;
        }

        await txn.insert(
          'comments',
          model.toDatabase(),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });

    debugPrint(
      'Cached ${apiComments.length} comments for local ticket $localTicketId',
    );
  }

  // âœ… Helper to build full image URL from relative path
  String _buildImageUrl(String? imagePath) {
    if (imagePath == null || imagePath.isEmpty) return '';

    // If already full URL, return as is
    if (imagePath.startsWith('http://') || imagePath.startsWith('https://')) {
      return imagePath;
    }

    // Build full URL from relative path
    // Remove /api from baseUrl for storage URLs (Laravel storage is at root, not under /api)
    final baseUrl = _api.baseUrl.replaceAll('/api', ''); // âœ… Remove /api

    // Remove leading slash if present
    final cleanPath =
        imagePath.startsWith('/') ? imagePath.substring(1) : imagePath;

    // Add /storage/ if not present (common Laravel storage path)
    final finalPath =
        cleanPath.startsWith('storage/') ? cleanPath : 'storage/$cleanPath';

    final fullUrl = '$baseUrl/$finalPath';
    debugPrint('Building image URL: $imagePath -> $fullUrl');

    return fullUrl;
  }

  int? get _serverTicketId {
    final fromCurrent = _currentTicket?.serverId;
    if (fromCurrent != null) return fromCurrent;
    if (widget.serverTicketId != null) return widget.serverTicketId;
    if (widget.ticketId > 0) return widget.ticketId;
    return null;
  }

  Map<String, dynamic> _parseChecklistFromContent(String content) {
    final lines = content.split(RegExp(r'\r\n|\n|\r'));
    final items = <Map<String, dynamic>>[];
    final notes = <String>[];

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final match =
          RegExp(r'^\s*\[( |x|X)\]\s*(.*)$').firstMatch(line.trimRight());
      if (match != null) {
        items.add({
          'line_index': i,
          'checked': (match.group(1) ?? ' ').toLowerCase() == 'x',
          'text': (match.group(2) ?? '').trim(),
        });
      } else if (line.trim().isNotEmpty) {
        notes.add(line);
      }
    }

    return {'items': items, 'notes': notes};
  }

  void _setChecklistFromTicketContent() {
    final parsed = _parseChecklistFromContent(_currentTicket?.content ?? '');
    _checklistItems = List<Map<String, dynamic>>.from(parsed['items'] as List);
    _checklistNotes =
        List<String>.from((parsed['notes'] as List).map((e) => '$e'));
  }

  bool get _hasChecklistItems => _checklistItems
      .any((item) => (item['text'] ?? '').toString().trim().isNotEmpty);

  Future<void> _loadChecklist({bool silent = false}) async {
    if (_checklistSaving) return;
    final serverTicketId = _serverTicketId;

    if (!silent && mounted) {
      setState(() => _checklistLoading = true);
    }

    try {
      if (serverTicketId == null) {
        _setChecklistFromTicketContent();
        return;
      }

      final response = await _api.getTicketChecklist(serverTicketId);
      final itemsRaw = (response['items'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
      final notesRaw = (response['notes'] as List? ?? const [])
          .map((e) => e.toString())
          .toList();

      if (!mounted) return;
      setState(() {
        _checklistItems = itemsRaw;
        _checklistNotes = notesRaw;
      });
    } catch (_) {
      // Fallback to local ticket content if checklist API is unavailable.
      if (!mounted) return;
      setState(() {
        _setChecklistFromTicketContent();
      });
    } finally {
      if (mounted) {
        setState(() => _checklistLoading = false);
      }
    }
  }

  Future<void> _replaceChecklist({
    required List<Map<String, dynamic>> items,
    required List<String> notes,
  }) async {
    final serverTicketId = _serverTicketId;

    setState(() => _checklistSaving = true);
    try {
      if (serverTicketId != null) {
        final response = await _api.replaceTicketChecklist(
          ticketId: serverTicketId,
          items: items,
          notes: notes,
        );
        if (!mounted) return;
        setState(() {
          _checklistItems = (response['items'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _checklistNotes = (response['notes'] as List? ?? const [])
              .map((e) => e.toString())
              .toList();
        });
      } else {
        final lines = [
          ...items.map((item) {
            final checked = item['checked'] == true;
            final text = (item['text'] ?? '').toString();
            return '${checked ? '[x]' : '[ ]'} $text';
          }),
          ...notes.where((n) => n.trim().isNotEmpty),
        ];
        await _syncService.updateTicket(
          ticketId: widget.ticketId,
          content: lines.join('\n'),
        );
        if (!mounted) return;
        setState(() {
          _checklistItems = items;
          _checklistNotes = notes;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _checklistSaving = false);
      }
    }
  }

  Future<void> _toggleChecklist(Map<String, dynamic> item) async {
    final serverTicketId = _serverTicketId;
    final lineIndex = (item['line_index'] as num?)?.toInt();
    final text = (item['text'] ?? '').toString();
    if (text.isEmpty) return;

    if (serverTicketId != null && lineIndex != null) {
      setState(() => _checklistSaving = true);
      try {
        final response = await _api.toggleTicketChecklistItem(
          ticketId: serverTicketId,
          lineIndex: lineIndex,
        );
        if (!mounted) return;
        setState(() {
          _checklistItems = (response['items'] as List? ?? const [])
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          _checklistNotes = (response['notes'] as List? ?? const [])
              .map((e) => e.toString())
              .toList();
        });
        return;
      } catch (_) {
        // fallback below
      } finally {
        if (mounted) {
          setState(() => _checklistSaving = false);
        }
      }
    }

    final updated = _checklistItems.map((e) {
      final sameLine = e['line_index'] == item['line_index'] &&
          e['text'].toString() == item['text'].toString();
      if (!sameLine) return Map<String, dynamic>.from(e);
      return {
        'line_index': e['line_index'],
        'checked': !(e['checked'] == true),
        'text': e['text'],
      };
    }).toList();

    await _replaceChecklist(items: updated, notes: _checklistNotes);
  }

  Future<void> _addChecklistItemDialog() async {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: LightColors.surface,
        title: Text('Tambah Checklist',
            style: TextStyle(color: LightColors.textPrimary)),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: TextStyle(color: LightColors.textPrimary),
          decoration: const InputDecoration(
            hintText: 'Contoh: Pasang switch backbone',
            hintStyle: TextStyle(color: LightColors.textMuted),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF4299E1),
            ),
            child: const Text('Tambah'),
          ),
        ],
      ),
    );

    final text = value?.trim() ?? '';
    if (text.isEmpty) return;

    final newItems = [..._checklistItems];
    newItems.add({
      'line_index': newItems.length,
      'checked': false,
      'text': text,
    });
    await _replaceChecklist(items: newItems, notes: _checklistNotes);
  }

  void _updateChecklistItemAttachments(
    Map<String, dynamic> item,
    List<Map<String, dynamic>> attachments,
  ) {
    setState(() {
      _checklistItems = _checklistItems.map((e) {
        final sameItem = item['id'] != null
            ? e['id'] == item['id']
            : (e['line_index'] == item['line_index'] &&
                e['text'].toString() == item['text'].toString());
        if (!sameItem) return e;
        final updated = Map<String, dynamic>.from(e);
        updated['attachments'] = attachments;
        return updated;
      }).toList();
    });
  }

  Future<void> _openChecklistFilterSheet() async {
    var completion = Set<ChecklistCompletion>.from(_checklistCompletionFilter);
    var dateRange = _checklistDateRange;
    var sort = _checklistSort;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: LightColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            String rangeLabel(DateTime? d) =>
                d == null ? '—' : DateFormat('d MMM yyyy').format(d);

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'Urutkan & Filter Checklist',
                          style: TextStyle(
                            color: LightColors.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () {
                            setSheetState(() {
                              completion = {};
                              dateRange = ChecklistDateRange.empty;
                              sort = ChecklistSort.createdAsc;
                            });
                          },
                          child: const Text('Bersihkan filter'),
                        ),
                      ],
                    ),
                    const Divider(color: LightColors.surfaceAlt),
                    const Text(
                      'Urutkan',
                      style: TextStyle(
                        color: LightColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    ...ChecklistSort.values.map(
                      (option) => RadioListTile<ChecklistSort>(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(option.label,
                            style: const TextStyle(color: LightColors.textPrimary)),
                        value: option,
                        groupValue: sort,
                        onChanged: (value) {
                          if (value != null) setSheetState(() => sort = value);
                        },
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Status checklist',
                      style: TextStyle(
                        color: LightColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      children: ChecklistCompletion.values.map((option) {
                        final selected = completion.contains(option);
                        return FilterChip(
                          label: Text(option.label),
                          selected: selected,
                          onSelected: (value) {
                            setSheetState(() {
                              if (value) {
                                completion.add(option);
                              } else {
                                completion.remove(option);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Tanggal dibuat',
                      style: TextStyle(
                        color: LightColors.textMuted,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: dateRange.from ?? DateTime.now(),
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2100),
                              );
                              if (picked != null) {
                                setSheetState(() => dateRange =
                                    ChecklistDateRange(from: picked, to: dateRange.to));
                              }
                            },
                            child: Text('Dari: ${rangeLabel(dateRange.from)}'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () async {
                              final picked = await showDatePicker(
                                context: context,
                                initialDate: dateRange.to ?? DateTime.now(),
                                firstDate: DateTime(2020),
                                lastDate: DateTime(2100),
                              );
                              if (picked != null) {
                                setSheetState(() => dateRange = ChecklistDateRange(
                                    from: dateRange.from, to: picked));
                              }
                            },
                            child: Text('Sampai: ${rangeLabel(dateRange.to)}'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: () {
                          setState(() {
                            _checklistCompletionFilter = completion;
                            _checklistDateRange = dateRange;
                            _checklistSort = sort;
                          });
                          Navigator.of(sheetContext).pop();
                        },
                        child: const Text('Terapkan'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildChecklistSection() {
    final total = _checklistItems.length;
    final done = _checklistItems.where((e) => e['checked'] == true).length;
    final progress = total == 0 ? 0.0 : done / total;
    final serverTicketId = _serverTicketId;
    final hasActiveFilter = _checklistCompletionFilter.isNotEmpty ||
        !_checklistDateRange.isEmpty ||
        _checklistSort != ChecklistSort.createdAsc;
    final visibleItems = filterAndSortChecklistItems(
      _checklistItems,
      completion: _checklistCompletionFilter,
      dateRange: _checklistDateRange,
      sort: _checklistSort,
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: LightColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.checklist_rtl, color: LightColors.textPrimary),
              const SizedBox(width: 8),
              const Text(
                'Checklist Pekerjaan',
                style: TextStyle(
                  color: LightColors.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: _checklistItems.isEmpty
                    ? null
                    : () => _openChecklistFilterSheet(),
                icon: Icon(
                  Icons.filter_list,
                  size: 20,
                  color: hasActiveFilter
                      ? AppColors.light.accent
                      : LightColors.textMuted,
                ),
                tooltip: 'Urutkan & filter checklist',
                visualDensity: VisualDensity.compact,
              ),
              TextButton.icon(
                onPressed:
                    _checklistSaving ? null : () => _addChecklistItemDialog(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Tambah'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: progress,
            minHeight: 7,
            borderRadius: BorderRadius.circular(999),
            color: const Color(0xFF48BB78),
            backgroundColor: LightColors.surfaceAlt,
          ),
          const SizedBox(height: 6),
          Text(
            '$done / $total selesai',
            style: const TextStyle(color: LightColors.textMuted, fontSize: 12),
          ),
          if (_checklistLoading) ...[
            const SizedBox(height: 10),
            const LinearProgressIndicator(minHeight: 2),
          ],
          const SizedBox(height: 10),
          if (_checklistItems.isEmpty)
            const Text(
              'Belum ada checklist. Tap "Tambah" untuk buat daftar kerja.',
              style: TextStyle(color: LightColors.textSecondary),
            )
          else if (visibleItems.isEmpty)
            const Text(
              'Tidak ada checklist yang sesuai filter.',
              style: TextStyle(color: LightColors.textSecondary),
            )
          else
            ...visibleItems.map(
              (item) {
                final checked = item['checked'] == true;
                final text = (item['text'] ?? '').toString();
                final itemId = item['id'] as String?;
                final createdAtRaw = item['created_at'];
                final createdAt = createdAtRaw == null
                    ? null
                    : DateTime.tryParse(createdAtRaw.toString());
                final attachments = (item['attachments'] as List?)
                        ?.whereType<Map>()
                        .map((e) => Map<String, dynamic>.from(e))
                        .toList() ??
                    const <Map<String, dynamic>>[];

                return Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: LightColors.background,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppColors.light.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkWell(
                        onTap: _checklistSaving
                            ? null
                            : () => _toggleChecklist(item),
                        borderRadius: BorderRadius.circular(8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(
                              checked
                                  ? Icons.check_box_rounded
                                  : Icons.check_box_outline_blank_rounded,
                              color: checked
                                  ? const Color(0xFF48BB78)
                                  : LightColors.textMuted,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    text,
                                    style: TextStyle(
                                      color: checked
                                          ? LightColors.textMuted
                                          : LightColors.textPrimary,
                                      decoration: checked
                                          ? TextDecoration.lineThrough
                                          : null,
                                    ),
                                  ),
                                  if (createdAt != null)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.calendar_today,
                                              size: 11,
                                              color: LightColors.textMuted),
                                          const SizedBox(width: 4),
                                          Text(
                                            DateFormat('d MMM yyyy')
                                                .format(createdAt),
                                            style: const TextStyle(
                                              color: LightColors.textMuted,
                                              fontSize: 11,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (serverTicketId != null)
                        Padding(
                          padding: const EdgeInsets.only(left: 32, top: 4),
                          child: ChecklistAttachments(
                            ticketId: serverTicketId,
                            itemId: itemId,
                            attachments: attachments,
                            onChanged: (updated) =>
                                _updateChecklistItemAttachments(item, updated),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _currentUserEmail = _auth.currentUser?.email; // âœ… ADD THIS
    _loadTicketDetails();
  }

  @override
  void dispose() {
    _commentController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _loadTicketDetails() {
    setState(() {
      _ticketDetailsFuture = _loadTicketOfflineFirst().then((ticket) {
        if (ticket.comments != null) {
          _cachedComments = ticket.comments;
        }
        _currentTicket = ticket;
        _setChecklistFromTicketContent();
        unawaited(_loadChecklist(silent: true));
        return ticket;
      });
      debugPrint('Loading ticket details for ID: ${widget.ticketId}');
    });
  }

  // âœ… Offline-first loading strategy with direct DB access
  Future<Ticket> _loadTicketOfflineFirst() async {
    try {
      debugPrint('Loading ticket ${widget.ticketId} from local database...');

      final db = await _dbHelper.database;

      // Prefer local id first to avoid collisions with another row's server_id.
      List<Map<String, dynamic>> results = await db.query(
        'tickets',
        where: 'id = ?',
        whereArgs: [widget.ticketId],
        limit: 1,
      );

      // If still not found, use explicit server id from caller.
      if (results.isEmpty && widget.serverTicketId != null) {
        debugPrint(
          'Not found by local ID, trying explicit server ID ${widget.serverTicketId}...',
        );
        results = await db.query(
          'tickets',
          where: 'server_id = ?',
          whereArgs: [widget.serverTicketId],
          limit: 1,
        );
      }

      // Backward compatibility for old callers passing server id in ticketId.
      if (results.isEmpty) {
        debugPrint('Not found by local ID, trying legacy server-id lookup...');
        results = await db.query(
          'tickets',
          where: 'server_id = ?',
          whereArgs: [widget.ticketId],
          limit: 1,
        );
      }

      if (results.isEmpty) {
        throw Exception('Ticket not found in local database');
      }

      final ticketData = results.first;
      final localTicket = Ticket.fromDatabase(ticketData);
      final localComments = await _loadCommentsFromLocal(
        localTicketId: localTicket.id,
        serverTicketId: localTicket.serverId,
      );
      final localTicketWithComments =
          localTicket.copyWith(comments: localComments);

      debugPrint(
          'Found ticket in local database: ${localTicketWithComments.name}');
      debugPrint(
        '   Local ID: ${localTicketWithComments.id}, Server ID: ${localTicketWithComments.serverId}',
      );
      debugPrint('   Local comments: ${localComments.length}');

      // Background refresh from server (non-blocking).
      _refreshFromServer(
        localTicketWithComments.id,
        serverTicketId:
            localTicketWithComments.serverId ?? widget.serverTicketId,
      );

      return localTicketWithComments;
    } catch (localError) {
      debugPrint('Local load failed: $localError');

      // Fallback to server (online mode)
      debugPrint('Trying to load from server...');
      final fallbackServerId = widget.serverTicketId ?? widget.ticketId;
      return await _loadTicketDetailsFromServer(
        serverTicketId: fallbackServerId,
      );
    }
  }

  void _refreshFromServer(int localTicketId, {int? serverTicketId}) async {
    if (_isRefreshing) {
      debugPrint('Refresh already in progress, skipping...');
      return;
    }

    if (serverTicketId == null) {
      debugPrint('Skipping background refresh: ticket has no server id yet');
      return;
    }

    if (_lastRefreshTime != null &&
        DateTime.now().difference(_lastRefreshTime!) <
            const Duration(seconds: 30)) {
      debugPrint('Refresh cooldown active, skipping...');
      return;
    }

    _isRefreshing = true;

    try {
      debugPrint('Background refresh from server...');

      await Future.delayed(const Duration(milliseconds: 500));

      final serverTicket = await _loadTicketDetailsFromServer(
        serverTicketId: serverTicketId,
      );

      final updatedTicket = serverTicket.copyWith(id: localTicketId);

      if (mounted) {
        final hasNewComments = (updatedTicket.comments?.length ?? 0) >
            (_cachedComments?.length ?? 0);
        final ticketChanged = _currentTicket?.name != updatedTicket.name ||
            _currentTicket?.content != updatedTicket.content ||
            _currentTicket?.statusName != updatedTicket.statusName ||
            _currentTicket?.priorityName != updatedTicket.priorityName ||
            !_sameMoment(_currentTicket?.estimation, updatedTicket.estimation);

        if (hasNewComments || ticketChanged) {
          setState(() {
            _currentTicket = updatedTicket;
            _cachedComments = updatedTicket.comments;
            _setChecklistFromTicketContent();
            _ticketDetailsFuture = Future.value(updatedTicket);
            debugPrint('UI updated with server data (changes detected)');
          });
          unawaited(_loadChecklist(silent: true));
        } else {
          _currentTicket = updatedTicket;
          _setChecklistFromTicketContent();
          debugPrint('Data updated silently (no UI changes needed)');
        }
      }

      _lastRefreshTime = DateTime.now();
    } catch (e) {
      debugPrint('Background refresh failed (offline mode): $e');
    } finally {
      _isRefreshing = false;
    }
  }

  Future<Ticket> _loadTicketDetailsFromServer({
    required int serverTicketId,
  }) async {
    try {
      debugPrint('Fetching ticket details from server for ID: $serverTicketId');
      final serverTicketData = await _api.getTicketDetails(serverTicketId);

      if (serverTicketData.isEmpty) {
        throw Exception('Server returned empty ticket data');
      }

      Map<String, dynamic> ticketData;
      if (serverTicketData.containsKey('data') &&
          serverTicketData['data'] != null) {
        ticketData = Map<String, dynamic>.from(serverTicketData['data']);
      } else {
        ticketData = Map<String, dynamic>.from(serverTicketData);
      }

      final db = await _dbHelper.database;
      final localTicketRows = await db.query(
        'tickets',
        columns: ['id', 'server_id'],
        where: 'server_id = ? OR id = ?',
        whereArgs: [serverTicketId, widget.ticketId],
        limit: 1,
      );
      final localTicketId = localTicketRows.isNotEmpty
          ? (localTicketRows.first['id'] as int)
          : widget.ticketId;

      final normalizedTicketData = _normalizeTicketPayload(
        Map<String, dynamic>.from(ticketData),
      );

      var commentMaps = _sanitizeCommentMaps(
        _extractCommentMaps(ticketData['comments']),
      );
      if (commentMaps.isEmpty) {
        final fromRoot = _sanitizeCommentMaps(
          _extractCommentMaps(serverTicketData['comments']),
        );
        if (fromRoot.isNotEmpty) commentMaps = fromRoot;
      }
      if (commentMaps.isEmpty) {
        try {
          commentMaps = _sanitizeCommentMaps(
            await _api.getComments(serverTicketId),
          );
          debugPrint(
            'Loaded ${commentMaps.length} comments from /tickets/$serverTicketId/comments',
          );
        } catch (e) {
          debugPrint('Failed loading comments from comments endpoint: $e');
        }
      }
      if (commentMaps.isNotEmpty) {
        normalizedTicketData['comments'] = commentMaps;
      }

      final projectId = _asInt(normalizedTicketData['project_id']) ??
          _asInt((normalizedTicketData['project'] is Map)
              ? normalizedTicketData['project']['id']
              : null) ??
          0;

      final serverTicket = Ticket.fromApiJson(
        normalizedTicketData,
        _auth.currentUser!.id,
        projectId,
      );

      if (commentMaps.isNotEmpty) {
        await _cacheCommentsToLocal(
          apiComments: commentMaps,
          localTicketId: localTicketId,
          loggedUserId: _auth.currentUser!.id,
        );
      }

      if ((serverTicket.comments?.isEmpty ?? true)) {
        final localComments = await _loadCommentsFromLocal(
          localTicketId: localTicketId,
          serverTicketId: serverTicket.serverId,
        );
        final withLocalComments =
            serverTicket.copyWith(comments: localComments);
        debugPrint(
          'Ticket loaded - Comments count: ${withLocalComments.comments?.length ?? 0}',
        );
        return withLocalComments;
      }

      debugPrint(
        'Ticket loaded - Comments count: ${serverTicket.comments?.length ?? 0}',
      );
      return serverTicket;
    } catch (e) {
      debugPrint('Error loading ticket details: $e');
      rethrow;
    }
  }

  bool get _canDelete => Permissions.canDeleteTicket;

  Future<void> _loadTicketDetailsQuietly() async {
    try {
      final ticket = await _loadTicketOfflineFirst();
      if (mounted) {
        _currentTicket = ticket;
        _setChecklistFromTicketContent();
        unawaited(_loadChecklist(silent: true));

        // âœ… SMART MERGE: Keep optimistic comments that haven't synced yet
        if (_cachedComments != null && ticket.comments != null) {
          // Find comments that are in cache but not in DB (pending sync)
          final pendingComments = _cachedComments!
              .where((cached) => cached.isSynced == false && cached.id <= 0)
              .toList();

          // Merge: DB comments + pending optimistic comments
          final mergedComments = [...ticket.comments!, ...pendingComments];

          debugPrint(
              'â„¹ï¸ Merged ${ticket.comments!.length} DB comments + ${pendingComments.length} pending');

          // âœ… FIX: Update with setState if there are changes
          if (mergedComments.length != _cachedComments!.length) {
            setState(() {
              _cachedComments = mergedComments;
            });
            debugPrint('âœ… UI updated with merged comments');
          } else {
            _cachedComments = mergedComments;
            debugPrint('â„¹ï¸ Comments merged silently (no UI change needed)');
          }
        } else {
          // âœ… FIX: Update with setState when cache is null or ticket comments changed
          final shouldUpdate = _cachedComments == null ||
              (_cachedComments?.length != ticket.comments?.length);

          if (shouldUpdate) {
            setState(() {
              _cachedComments = ticket.comments;
            });
            debugPrint('âœ… UI updated with ticket comments');
          } else {
            _cachedComments = ticket.comments;
            debugPrint('â„¹ï¸ Ticket data updated quietly');
          }
        }
      }
    } catch (e) {
      debugPrint('âš ï¸ Quiet reload failed: $e');
    }
  }

  Future<void> _pickImageFromCamera() async {
    try {
      final XFile? photo = await _imagePicker.pickImage(
        source: ImageSource.camera,
        maxWidth: 1920,
        maxHeight: 1920,
        imageQuality: 85,
      );

      if (photo == null) return;

      setState(() {
        _selectedImage = File(photo.path);
      });

      debugPrint('Image captured: ${photo.path}');
    } catch (e) {
      debugPrint('Error picking image: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengambil foto: $e'),
            backgroundColor: const Color(0xFFF56565),
          ),
        );
      }
    }
  }

  void _removeSelectedImage() {
    setState(() {
      _selectedImage = null;
    });
  }

  Future<String> _saveImagePermanently(File imageFile) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'comment_${widget.ticketId}_$timestamp.jpg';
      final savedPath = path.join(appDir.path, 'comment_images', fileName);

      final directory = Directory(path.dirname(savedPath));
      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      final savedFile = await imageFile.copy(savedPath);
      debugPrint('Image saved to: $savedPath');

      return savedFile.path;
    } catch (e) {
      debugPrint('Error saving image: $e');
      rethrow;
    }
  }

  Future<void> _deleteTicket() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: LightColors.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title:
            const Text('Hapus Tiket?', style: TextStyle(color: LightColors.textPrimary)),
        content: const Text(
          'Aksi ini tidak dapat dibatalkan.',
          style: TextStyle(color: LightColors.textSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child:
                const Text('Batal', style: TextStyle(color: LightColors.textMuted)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFF56565),
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (ok != true) return;

    try {
      await _syncService.deleteTicket(widget.ticketId);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Tiket berhasil dihapus!'),
          backgroundColor: Color(0xFF48BB78),
        ),
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal hapus ticket: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    }
  }

  Future<void> _handleTransferTicket() async {
    if (_currentTicket == null) return;

    try {
      final projects = await _syncService.getProjects();

      final currentProjectId = _currentTicket!.projectId;
      final otherProjects =
          projects.where((p) => p.id != currentProjectId).toList();

      if (otherProjects.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Tidak ada project lain untuk transfer ticket'),
            backgroundColor: Color(0xFFF56565),
          ),
        );
        return;
      }

      final selectedProject = await showDialog<Project>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: LightColors.surface,
          title: const Text(
            'Transfer Ticket',
            style: TextStyle(color: LightColors.textPrimary, fontWeight: FontWeight.bold),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Pilih project tujuan:',
                  style: TextStyle(color: LightColors.textMuted, fontSize: 14),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: LightColors.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    _currentTicket!.title,
                    style: const TextStyle(
                      color: LightColors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Container(
                  constraints: const BoxConstraints(maxHeight: 300),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: otherProjects.length,
                    itemBuilder: (context, index) {
                      final project = otherProjects[index];
                      return Card(
                        color: LightColors.surfaceAlt,
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text(
                            project.name,
                            style: TextStyle(
                              color: LightColors.textPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          trailing: const Icon(
                            Icons.arrow_forward,
                            color: Color(0xFF4299E1),
                          ),
                          onTap: () => Navigator.of(context).pop(project),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(
                'Batal',
                style: TextStyle(color: LightColors.textMuted),
              ),
            ),
          ],
        ),
      );

      if (selectedProject == null) return;

      final shouldTransfer = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: LightColors.surface,
          title: Text('Konfirmasi Transfer',
              style: TextStyle(color: LightColors.textPrimary)),
          content: RichText(
            text: TextSpan(
              style: TextStyle(color: LightColors.textMuted),
              children: [
                const TextSpan(text: 'Transfer ticket "'),
                TextSpan(
                  text: _currentTicket!.title,
                  style: TextStyle(
                      fontWeight: FontWeight.bold, color: LightColors.textPrimary),
                ),
                const TextSpan(text: '" ke project "'),
                TextSpan(
                  text: selectedProject.name,
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, color: Color(0xFF4299E1)),
                ),
                const TextSpan(text: '"?'),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text('Batal',
                  style: TextStyle(color: LightColors.textMuted)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF4299E1)),
              child:
                  const Text('Transfer', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );

      if (shouldTransfer != true) return;

      await _syncService.transferTicket(
        ticketId: widget.ticketId,
        targetProjectId: selectedProject.id,
      );

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ticket dipindahkan ke "${selectedProject.name}"'),
          backgroundColor: const Color(0xFF48BB78),
        ),
      );

      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal transfer: $e'),
          backgroundColor: const Color(0xFFF56565),
        ),
      );
    }
  }

  Future<void> _openEditSheet() async {
    if (_currentTicket == null) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => EditTicketSheet(
        ticket: _currentTicket!,
        onSave: ({description, responsibleUserIds}) async {
          try {
            // Show loading overlay
            if (mounted) {
              LoadingOverlay.show(context, message: 'Menyimpan perubahan...');
            }

            // Update ticket directly on server
            await _syncService.updateTicket(
              ticketId: widget.ticketId,
              content: description, // âœ… FIX (bukan description:)
              responsibleUserIds: responsibleUserIds,
            );

            // Hide loading
            LoadingOverlay.hide();

            if (!mounted) return;

            // Show success message
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Perubahan berhasil disimpan!'),
                backgroundColor: Color(0xFF48BB78),
              ),
            );

            // Reload ticket details
            _loadTicketDetails();
          } catch (e) {
            LoadingOverlay.hide();

            if (!mounted) return;

            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text('Gagal menyimpan: $e'),
                backgroundColor: const Color(0xFFF56565),
              ),
            );

            rethrow; // Let EditTicketSheet handle the error too
          }
        },
      ),
    );
  }

  Future<void> _addComment() async {
    final content = _commentController.text.trim();
    debugPrint('Adding comment: "$content"');

    if (content.isEmpty && _selectedImage == null) {
      debugPrint('Content and image are empty, returning');
      return;
    }

    setState(() => _isAddingComment = true);

    try {
      String? imagePath;

      // Save image if selected
      if (_selectedImage != null) {
        imagePath = await _saveImagePermanently(_selectedImage!);
        debugPrint('Image saved permanently: $imagePath');
      }

      debugPrint('ðŸ’¾ Saving comment to local database (offline-first)...');
      debugPrint('   Ticket local ID: ${_currentTicket!.id}');
      debugPrint('   Content: $content');

      final ticketIdToUse = _currentTicket!.id;

      if (ticketIdToUse == 0) {
        throw Exception('Invalid ticket local ID - cannot create comment');
      }

      // âœ… OPTIMISTIC UI UPDATE - Add comment to cache immediately
      final tempCommentId = -DateTime.now().microsecondsSinceEpoch;
      final tempComment = Comment(
        id: tempCommentId,
        loggedUserId: _auth.currentUser!.id,
        ticketId: ticketIdToUse,
        authorServerId: _auth.currentUser!.id,
        authorName: _auth.currentUser?.name ?? 'You',
        authorEmail: _auth.currentUser?.email,
        content: content,
        localImagePath: imagePath,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        isSynced: false,
        syncStatus: SyncStatus.pending,
      );

      // âœ… Update UI immediately (optimistic) - User sees comment right away
      setState(() {
        _cachedComments = [...?_cachedComments, tempComment];
      });

      // âœ… Clear input immediately for better UX
      _commentController.clear();
      _removeSelectedImage();
      FocusScope.of(context).unfocus();

      // âœ… Scroll to bottom smoothly
      Future.delayed(const Duration(milliseconds: 100), () {
        if (_scrollController.hasClients) {
          _scrollController.animateTo(
            _scrollController.position.maxScrollExtent,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOut,
          );
        }
      });

      // âœ… Save to database in background
      final savedComment = await _syncService.createComment(
        ticketId: ticketIdToUse,
        content: content,
        localImagePath: imagePath,
      );

      if (mounted) {
        setState(() {
          final current = [...?_cachedComments];
          final tempIndex = current.indexWhere((c) => c.id == tempCommentId);
          if (tempIndex != -1) {
            current[tempIndex] = savedComment;
          } else {
            current.add(savedComment);
          }
          _cachedComments = current;
        });
      }

      debugPrint('âœ… Comment saved locally, will sync when online');

      // âœ… Reload ticket data without flickering
      await _loadTicketDetailsQuietly();

      // Show success message
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Komentar ditambahkan'),
            backgroundColor: Color(0xFF10B981),
            duration: Duration(seconds: 1),
          ),
        );
      }
    } catch (e) {
      debugPrint('ERROR adding comment: $e');

      // âœ… Revert optimistic update on error
      _loadTicketDetails();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menambahkan komentar: ${e.toString()}'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isAddingComment = false);
      }
    }
  }

  Future<void> _openStatusSheet() async {
    if (_currentTicket == null) return;

    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: LightColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TicketDetailSheet(
        ticket: _currentTicket!,
        onStatusChanged: (ticketToUpdate, newStatus) async {
          try {
            // Show loading overlay
            if (mounted) {
              LoadingOverlay.show(context, message: 'Mengubah status...');
            }

            // Update status directly on server
            await _syncService.updateTicket(
              ticketId: widget.ticketId,
              status: newStatus,
            );

            // Hide loading
            LoadingOverlay.hide();

            if (!mounted) return;

            // Show success animation
            await LoadingOverlay.showSuccess(
              context,
              message: 'Status diubah!',
              duration: Duration(milliseconds: 800),
            );

            // Haptic feedback
            HapticFeedback.lightImpact();

            // Balik ke board screen
            Navigator.pop(context, true);
          } catch (e) {
            LoadingOverlay.hide();

            if (!mounted) return;

            HapticFeedback.heavyImpact();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Row(
                  children: [
                    Icon(Icons.error_outline, color: Colors.white, size: 20),
                    SizedBox(width: 8),
                    Expanded(child: Text('Gagal ubah status: $e')),
                  ],
                ),
                backgroundColor: const Color(0xFFF56565),
                duration: Duration(seconds: 3),
              ),
            );
          }
        },
      ),
    );
  }

  Widget _statusChip(String? status) {
    final s = (status ?? 'todo').toLowerCase();
    final textColor = StatusColors.ticketStatus(s);
    final bgColor = textColor.withOpacity(0.2);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        s == 'in progress'
            ? 'In Progress'
            : s[0].toUpperCase() + s.substring(1),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }

  Widget _priorityChip(String? priority) {
    final p = (priority ?? 'normal').toLowerCase();
    final textColor = StatusColors.ticketPriority(p);
    final bgColor = textColor.withOpacity(0.2);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        p.toUpperCase(),
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Color(0xFFF7FAFC),
      statusBarIconBrightness: Brightness.dark,
    ));

    return Scaffold(
      backgroundColor: LightColors.background,
      appBar: AppBar(
        backgroundColor: LightColors.surface,
        foregroundColor: LightColors.textPrimary,
        title: Text(
          widget.ticketTitle,
          style: const TextStyle(fontWeight: FontWeight.w600),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadTicketDetails,
            tooltip: 'Refresh',
          ),
          IconButton(
            icon: const Icon(Icons.arrow_forward),
            onPressed: _handleTransferTicket,
            tooltip: 'Transfer ke Project Lain',
          ),
          PopupMenuButton<String>(
            icon: Icon(Icons.more_vert, color: LightColors.textPrimary),
            color: LightColors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            onSelected: (value) {
              switch (value) {
                case 'edit':
                  _openEditSheet();
                  break;
                case 'delete':
                  if (_canDelete) _deleteTicket();
                  break;
              }
            },
            itemBuilder: (context) => [
              PopupMenuItem(
                value: 'edit',
                child: Row(
                  children: [
                    const Icon(Icons.edit, color: Color(0xFF4299E1), size: 20),
                    const SizedBox(width: 12),
                    Text(
                      'Edit ticket',
                      style: TextStyle(color: LightColors.textPrimary),
                    ),
                  ],
                ),
              ),
              if (_canDelete)
                PopupMenuItem(
                  value: 'delete',
                  child: Row(
                    children: [
                      const Icon(Icons.delete, color: Color(0xFFF56565), size: 20),
                      const SizedBox(width: 12),
                      Text(
                        'Hapus ticket',
                        style: TextStyle(color: LightColors.textPrimary),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
      body: FutureBuilder<Ticket>(
        future: _ticketDetailsFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(
                color: Color(0xFF4299E1),
                strokeWidth: 3,
              ),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 48,
                    color: LightColors.textMuted,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Error: ${snapshot.error}',
                    style: TextStyle(color: LightColors.textMuted),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: _loadTicketDetails,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF4299E1),
                      foregroundColor: Colors.white,
                    ),
                    child: const Text('Coba Lagi'),
                  ),
                ],
              ),
            );
          }

          if (!snapshot.hasData) {
            return Center(
              child: Text(
                'Gagal memuat data tiket.',
                style: TextStyle(color: LightColors.textMuted),
              ),
            );
          }

          final ticket = snapshot.data!;
          _currentTicket = ticket;

          return Column(
            children: [
              Expanded(
                child: ListView(
                  controller: _scrollController,
                  padding: const EdgeInsets.all(20),
                  children: [
                    // Title
                    Text(
                      ticket.title,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: LightColors.textPrimary,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (!_hasChecklistItems) ...[
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: LightColors.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          (parse(ticket.description ?? '')
                                      .documentElement
                                      ?.text
                                      .trim()
                                      .isNotEmpty ==
                                  true)
                              ? parse(ticket.description ?? '')
                                      .documentElement
                                      ?.text ??
                                  'Tidak ada deskripsi.'
                              : 'Tidak ada deskripsi.',
                          style: TextStyle(
                            color: LightColors.textSecondary,
                            fontSize: 16,
                            height: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],

                    _buildChecklistSection(),

                    const SizedBox(height: 16),

                    // Status and Priority row
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: LightColors.surface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.flag_outlined,
                                        size: 18, color: LightColors.textMuted),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Status',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: LightColors.textPrimary,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _statusChip(ticket.status),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: LightColors.surface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(Icons.priority_high,
                                        size: 18, color: LightColors.textMuted),
                                    const SizedBox(width: 8),
                                    Text(
                                      'Priority',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: LightColors.textPrimary,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                _priorityChip(ticket.priority),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Deadline if exists
                    if (ticket.deadline != null)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: LightColors.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.schedule,
                                    size: 18, color: LightColors.textMuted),
                                const SizedBox(width: 8),
                                Text(
                                  'Deadline',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w600,
                                    color: LightColors.textPrimary,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              DateFormat("EEEE, d MMMM yyyy â€¢ HH:mm")
                                  .format(ticket.deadline!),
                              style: TextStyle(
                                color: LightColors.textSecondary,
                                fontSize: 15,
                              ),
                            ),
                          ],
                        ),
                      ),

                    const SizedBox(height: 16),

                    // Change Status Button
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _openStatusSheet,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF4299E1),
                          side: const BorderSide(color: Color(0xFF4299E1)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: const Icon(Icons.edit, size: 18),
                        label: const Text(
                          'Ubah Status',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),

                    const SizedBox(height: 32),
                    // Comments section
                    Text(
                      'Komentar',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: LightColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 16),

                    if (((_cachedComments ?? ticket.comments) ?? []).isEmpty)
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: LightColors.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          children: [
                            Icon(
                              Icons.comment_outlined,
                              size: 32,
                              color: LightColors.textMuted,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Belum ada komentar',
                              style: TextStyle(
                                color: LightColors.textMuted,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ...(_cachedComments ?? ticket.comments)!.map((comment) {
                        // âœ… Check if comment is from current user
                        final isMyComment =
                            comment.authorEmail == _currentUserEmail ||
                                comment.userName.toLowerCase() == 'you' ||
                                comment.authorName == _auth.currentUser?.name;
                        final isPendingComment = !comment.isSynced ||
                            comment.syncStatus == SyncStatus.pending ||
                            comment.syncStatus == SyncStatus.syncing;
                        final isErrorComment =
                            comment.syncStatus == SyncStatus.error;

                        return Padding(
                          padding: EdgeInsets.only(
                            left: isMyComment ? 60.0 : 8.0,
                            right: isMyComment ? 8.0 : 60.0,
                            bottom: 8.0,
                          ),
                          child: Row(
                            mainAxisAlignment: isMyComment
                                ? MainAxisAlignment.end
                                : MainAxisAlignment.start,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // âœ… Avatar for others (left side)
                              if (!isMyComment) ...[
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: const Color(0xFF4299E1),
                                  child: Text(
                                    comment.userName.isNotEmpty
                                        ? comment.userName[0].toUpperCase()
                                        : '?',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                              ],

                              // âœ… Chat bubble
                              Flexible(
                                child: Column(
                                  crossAxisAlignment: isMyComment
                                      ? CrossAxisAlignment.end
                                      : CrossAxisAlignment.start,
                                  children: [
                                    // âœ… Name (only for others)
                                    if (!isMyComment)
                                      Padding(
                                        padding: const EdgeInsets.only(
                                            left: 12, bottom: 4),
                                        child: Text(
                                          comment.userName,
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF4299E1),
                                          ),
                                        ),
                                      ),

                                    // âœ… Chat bubble container
                                    Container(
                                      decoration: BoxDecoration(
                                        color: isMyComment
                                            ? const Color(
                                                0xFF10B981) // Green for my messages
                                            : LightColors
                                                .surfaceAlt, // Gray for others
                                        borderRadius: BorderRadius.only(
                                          topLeft: Radius.circular(
                                              isMyComment ? 16 : 4),
                                          topRight: Radius.circular(
                                              isMyComment ? 4 : 16),
                                          bottomLeft: const Radius.circular(16),
                                          bottomRight:
                                              const Radius.circular(16),
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color:
                                                Colors.black.withOpacity(0.1),
                                            blurRadius: 4,
                                            offset: const Offset(0, 2),
                                          ),
                                        ],
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          // âœ… Comment content
                                          Text(
                                            parse(comment.content)
                                                    .documentElement
                                                    ?.text ??
                                                '',
                                            style: TextStyle(
                                              color: isMyComment
                                                  ? Colors.white
                                                  : AppColors
                                                      .light.textPrimary,
                                              fontSize: 15,
                                              height: 1.4,
                                            ),
                                          ),

                                          // âœ… Handle both local and server images
                                          if (comment.hasLocalImage) ...[
                                            const SizedBox(height: 8),
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              child: Image.file(
                                                File(comment.localImagePath!),
                                                fit: BoxFit.cover,
                                                errorBuilder: (context, error,
                                                    stackTrace) {
                                                  return Container(
                                                    padding:
                                                        const EdgeInsets.all(
                                                            12),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black
                                                          .withOpacity(0.2),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                    child: const Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(Icons.broken_image,
                                                            color:
                                                                Colors.white70,
                                                            size: 16),
                                                        SizedBox(width: 6),
                                                        Text(
                                                          'Gambar tidak dapat dimuat',
                                                          style: TextStyle(
                                                            color:
                                                                Colors.white70,
                                                            fontSize: 12,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  );
                                                },
                                              ),
                                            ),
                                          ] else if (comment.imageUrl != null &&
                                              comment.imageUrl!.isNotEmpty) ...[
                                            const SizedBox(height: 8),
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              child: Image.network(
                                                _buildImageUrl(
                                                    comment.imageUrl),
                                                fit: BoxFit.cover,
                                                loadingBuilder: (context, child,
                                                    loadingProgress) {
                                                  if (loadingProgress == null)
                                                    return child;
                                                  return Container(
                                                    height: 150,
                                                    decoration: BoxDecoration(
                                                      color: Colors.black
                                                          .withOpacity(0.2),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                    child: const Center(
                                                      child:
                                                          CircularProgressIndicator(
                                                        color: Colors.white70,
                                                        strokeWidth: 2,
                                                      ),
                                                    ),
                                                  );
                                                },
                                                errorBuilder: (context, error,
                                                    stackTrace) {
                                                  return Container(
                                                    padding:
                                                        const EdgeInsets.all(
                                                            12),
                                                    decoration: BoxDecoration(
                                                      color: Colors.black
                                                          .withOpacity(0.2),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                              8),
                                                    ),
                                                    child: const Row(
                                                      mainAxisSize:
                                                          MainAxisSize.min,
                                                      children: [
                                                        Icon(Icons.broken_image,
                                                            color:
                                                                Colors.white70,
                                                            size: 16),
                                                        SizedBox(width: 6),
                                                        Text(
                                                          'Gambar tidak dapat dimuat',
                                                          style: TextStyle(
                                                            color:
                                                                Colors.white70,
                                                            fontSize: 12,
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  );
                                                },
                                              ),
                                            ),
                                          ],

                                          // âœ… Timestamp
                                          const SizedBox(height: 4),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                DateFormat('HH:mm')
                                                    .format(comment.createdAt),
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: isMyComment
                                                      ? Colors.white
                                                          .withOpacity(0.8)
                                                      : LightColors.textMuted,
                                                ),
                                              ),
                                              if (isMyComment) ...[
                                                const SizedBox(width: 6),
                                                Icon(
                                                  isErrorComment
                                                      ? Icons.error_outline
                                                      : isPendingComment
                                                          ? Icons.schedule
                                                          : Icons.done_all,
                                                  size: 12,
                                                  color: isErrorComment
                                                      ? const Color(0xFFF56565)
                                                      : Colors.white
                                                          .withOpacity(0.85),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),

                              // âœ… Avatar for current user (right side)
                              if (isMyComment) ...[
                                const SizedBox(width: 8),
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: const Color(0xFF10B981),
                                  child: Text(
                                    _auth.currentUser?.name.isNotEmpty == true
                                        ? _auth.currentUser!.name[0]
                                            .toUpperCase()
                                        : 'Y',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 14,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              ),
              _buildCommentInput(),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCommentInput() {
    return Container(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        left: 16,
        right: 16,
        top: 16,
      ),
      decoration: BoxDecoration(
        color: LightColors.surface,
        border: Border(top: BorderSide(color: LightColors.surfaceAlt, width: 1)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Image preview
          if (_selectedImage != null) ...[
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              child: Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.file(
                      _selectedImage!,
                      height: 200,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: GestureDetector(
                      onTap: _removeSelectedImage,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: Color(0xFFF56565),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close,
                          color: Colors.white,
                          size: 20,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.7),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.access_time,
                              size: 14, color: Colors.white),
                          const SizedBox(width: 4),
                          Text(
                            DateFormat('HH:mm:ss').format(DateTime.now()),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // Input row
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Camera button
              Container(
                height: 48,
                width: 48,
                decoration: BoxDecoration(
                  color: LightColors.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: IconButton(
                  icon: Icon(Icons.camera_alt, color: LightColors.textPrimary),
                  onPressed: _isAddingComment ? null : _pickImageFromCamera,
                ),
              ),
              const SizedBox(width: 12),

              // Text field
              Expanded(
                child: TextField(
                  controller: _commentController,
                  style: TextStyle(color: LightColors.textPrimary),
                  maxLines: null,
                  textInputAction: TextInputAction.newline,
                  decoration: InputDecoration(
                    hintText: 'Tulis komentar...',
                    hintStyle: TextStyle(color: LightColors.textMuted),
                    filled: true,
                    fillColor: LightColors.surfaceAlt,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Send button
              Container(
                height: 48,
                width: 48,
                decoration: BoxDecoration(
                  color: const Color(0xFF4299E1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: IconButton(
                  icon: _isAddingComment
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor:
                                AlwaysStoppedAnimation<Color>(Colors.white),
                          ),
                        )
                      : const Icon(Icons.send, color: Colors.white),
                  onPressed: _isAddingComment ? null : _addComment,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
