/// What a new page is called, worked out from the page before it.
///
/// Teaching runs in sessions, and a notebook of sessions is named in a series:
/// "Day 1", "Day 2"; "Agentic Fundamentals 1", "Agentic Fundamentals 2". So a
/// new page continues the series instead of arriving as "Untitled page":
///
/// * made on a LATER day than the previous page → its number goes up one
///   ("Day 1" → "Day 2"; a title with no number counts as 1, so
///   "Introduction" → "Introduction 2");
/// * made on the SAME day → the time of day is added ("Day 1 - Afternoon"):
///   Forenoon before noon, Afternoon until 5 pm, Evening after.
///
/// The default "Untitled page" stays untitled, and a title already taken in
/// the notebook is never repeated. It is only a starting name; the page can be
/// renamed like any other.
library;

const untitledPageTitle = 'Untitled page';

const _partsOfDay = ['Forenoon', 'Afternoon', 'Evening'];

/// Forenoon before 12:00, Afternoon 12:00–16:59, Evening from 17:00.
String partOfDay(DateTime t) => t.hour < 12
    ? 'Forenoon'
    : t.hour < 17
        ? 'Afternoon'
        : 'Evening';

/// [title] without a time-of-day ending: "Day 1 - Afternoon 2" → "Day 1".
String withoutPartOfDay(String title) {
  final m = RegExp(
          '^(.*?)\\s*-\\s*(${_partsOfDay.join('|')})(\\s+\\d+)?\$',
          caseSensitive: false)
      .firstMatch(title.trim());
  return (m == null ? title : m.group(1)!).trim();
}

/// The title for a page made at [now], after a page titled [previousTitle]
/// that was made at [previousCreatedAt] (ms since epoch). [taken] holds the
/// titles already in the notebook.
String suggestNextPageTitle({
  required String? previousTitle,
  required int? previousCreatedAt,
  required DateTime now,
  Iterable<String> taken = const [],
}) {
  final prev = previousTitle?.trim() ?? '';
  if (prev.isEmpty ||
      prev.toLowerCase() == untitledPageTitle.toLowerCase() ||
      previousCreatedAt == null) {
    return untitledPageTitle;
  }
  final used = {for (final t in taken) t.trim().toLowerCase()};
  bool free(String t) => !used.contains(t.toLowerCase());
  final base = withoutPartOfDay(prev);
  if (base.isEmpty) return untitledPageTitle;

  final then = DateTime.fromMillisecondsSinceEpoch(previousCreatedAt);
  final sameDay =
      then.year == now.year && then.month == now.month && then.day == now.day;

  if (sameDay) {
    final first = '$base - ${partOfDay(now)}';
    if (free(first)) return first;
    for (var n = 2;; n++) {
      final t = '$first $n';
      if (free(t)) return t;
    }
  }

  // A later day: the next number in the series, skipping any already used.
  final m = RegExp(r'^(.*?)(\d+)$').firstMatch(base);
  final stem = m == null ? '$base ' : m.group(1)!;
  final digits = m?.group(2);
  var n = digits == null ? 2 : int.parse(digits) + 1;
  final width = digits?.length ?? 1;
  while (true) {
    final t = '$stem${n.toString().padLeft(width, '0')}';
    if (free(t)) return t;
    n++;
  }
}
