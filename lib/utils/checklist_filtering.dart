/// Dart port of upm-web's `lib/checklist-filtering.ts` so the mobile
/// checklist offers the same sort/filter semantics as the web app.
enum ChecklistSort { titleAsc, titleDesc, createdDesc, createdAsc }

enum ChecklistCompletion { open, done }

extension ChecklistSortLabel on ChecklistSort {
  String get label {
    switch (this) {
      case ChecklistSort.titleAsc:
        return 'Abjad A–Z';
      case ChecklistSort.titleDesc:
        return 'Abjad Z–A';
      case ChecklistSort.createdDesc:
        return 'Tanggal terbaru';
      case ChecklistSort.createdAsc:
        return 'Tanggal terlama';
    }
  }
}

extension ChecklistCompletionLabel on ChecklistCompletion {
  String get label {
    switch (this) {
      case ChecklistCompletion.open:
        return 'Belum selesai';
      case ChecklistCompletion.done:
        return 'Selesai';
    }
  }
}

class ChecklistDateRange {
  final DateTime? from;
  final DateTime? to;

  const ChecklistDateRange({this.from, this.to});

  bool get isEmpty => from == null && to == null;

  static const empty = ChecklistDateRange();
}

DateTime? _parseDate(dynamic value) {
  if (value == null) return null;
  final s = value.toString();
  if (s.isEmpty) return null;
  return DateTime.tryParse(s);
}

/// Filters and sorts checklist items the same way the web app does:
/// optional completion filter, optional created-date range, then sort by
/// title (A–Z/Z–A) or by creation date (newest/oldest first).
List<Map<String, dynamic>> filterAndSortChecklistItems(
  List<Map<String, dynamic>> items, {
  Set<ChecklistCompletion> completion = const {},
  ChecklistDateRange dateRange = ChecklistDateRange.empty,
  ChecklistSort sort = ChecklistSort.createdAsc,
}) {
  final from = dateRange.from;
  final to = dateRange.to;

  final filtered = items.where((item) {
    if (completion.isNotEmpty) {
      final isDone = item['checked'] == true;
      final state =
          isDone ? ChecklistCompletion.done : ChecklistCompletion.open;
      if (!completion.contains(state)) return false;
    }

    if (from != null || to != null) {
      final createdAt = _parseDate(item['created_at']);
      if (createdAt == null) return false;
      if (from != null && createdAt.isBefore(from)) return false;
      if (to != null && createdAt.isAfter(to)) return false;
    }

    return true;
  }).toList();

  filtered.sort((left, right) {
    if (sort == ChecklistSort.titleAsc || sort == ChecklistSort.titleDesc) {
      final comparison = (left['text'] ?? '')
          .toString()
          .toLowerCase()
          .compareTo((right['text'] ?? '').toString().toLowerCase());
      return sort == ChecklistSort.titleAsc ? comparison : -comparison;
    }

    final leftDate = _parseDate(left['created_at']);
    final rightDate = _parseDate(right['created_at']);
    if (leftDate == null && rightDate == null) return 0;
    if (leftDate == null) return 1;
    if (rightDate == null) return -1;
    return sort == ChecklistSort.createdDesc
        ? rightDate.compareTo(leftDate)
        : leftDate.compareTo(rightDate);
  });

  return filtered;
}
