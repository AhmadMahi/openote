/// A lesson laid out down ONE paged page: sections and subsections, each with
/// the number of sheets planned for it. (Experimental; on in Settings.)
///
/// Three pure parts, kept apart from the app so each can be tested alone:
///
/// * [parsePageOutline] reads the outline an AI writes from
///   [pageOutlinePrompt] (or one typed by hand).
/// * [planPageOutline] decides which sheet, and how far down it, every heading
///   goes.
/// * [outlineSegments] looks at a page already written on and reports, for
///   each stretch between headings, whether it was used, how far the writing
///   in it reaches, and which blank sheets trail at its end. The app uses that
///   to remove the pages a finished section did not need.
///
/// On the page itself a heading is an ordinary text box (`# 1. Title`) that
/// carries `outline: 1` or `outline: 2` in its content. That is all that marks
/// it: the contents panel is read off the page, so a heading moves with every
/// page that is inserted, moved or deleted, and renaming it is just typing.
library;

import 'dart:math' as math;

/// One subsection of a section, with its own page count when the outline
/// gave one.
class PageOutlineSub {
  const PageOutlineSub(this.title, {this.pages});
  final String title;
  final int? pages;
}

/// One section, its planned page count when given, and its subsections.
class PageOutlineSection {
  PageOutlineSection(this.title, {this.pages});
  final String title;
  final int? pages;
  final List<PageOutlineSub> subs = [];
}

/// The prompt to paste into any AI. Kept apart from the parser and the dialog
/// so the wording can change without touching either.
const pageOutlinePrompt = '''
I teach from a note app that lays one page out as sections and subsections, with a planned number of handwritten pages for each. Plan this session for me.

Topic: [what the session covers, who it is for, and how long it runs]

Reply with ONLY the outline, in exactly this format:

# Section title | 3 pages
## Subsection title
## Subsection title

# Next section title | 2 pages
## Subsection title

Rules:
- A line starting with "# " is a section. A line starting with "## " is a subsection of the section above it.
- Put the planned number of pages after each section, like " | 3 pages". A subsection can have its own count too, like "## Chunking | 1 page".
- Keep every title short, under 60 characters, and do not number them. The app numbers them.
- No introduction, explanation or notes before or after the outline.
''';

/// The most an import will lay out, so a runaway paste cannot make a page of
/// a thousand sheets.
const maxOutlineSections = 40;
const maxOutlineSubs = 20;
const maxSheetsPerSection = 20;
const maxOutlineSheets = 150;

final _fence = RegExp(r'^\s*(```|~~~)');
final _heading = RegExp(r'^(#{1,6})\s*(.*)$');
final _sectionLabel = RegExp(
    r'^(?:section|part|module|chapter|unit)'
    r'(?:\s*\d+\s*[:.)\-–—]|\s*:)\s*',
    caseSensitive: false);
final _subLabel = RegExp(r'^(?:sub-?section|sub-?topic|topic)\s*[:\-]\s*',
    caseSensitive: false);
final _bullet = RegExp(r'^(?:[-*+•▪◦‣]|\d+[.)])\s+');
final _dottedNumber = RegExp(r'^\d+(?:\.\d+)+\.?\s+');

/// "| 3 pages", "(3 pages)", "- 2 pp", ", 1 page", "[3]" at the end of a line.
final _pagesTail = RegExp(
    r'\s*[|(\[{,;:\-–—]?\s*(?:about\s+|~\s*)?(\d{1,3})\s*'
    r'(?:pages?|pgs?|pp|p|sheets?)\.?\s*[)\]}]?\s*$',
    caseSensitive: false);
final _bareCount = RegExp(r'\s*[(\[]\s*(\d{1,3})\s*[)\]]\s*$');

/// Numbering the AI added anyway ("1.", "2)", "1.2"): the app numbers the
/// headings itself, so a second number would read "1. 1. Intro". A plain
/// number followed by a word ("2024 roadmap") is a title and stays.
final _leadNumber = RegExp(r'^(?:\d+(?:\.\d+)+\.?|\d+[.):])\s+');

/// Read an outline.
///
/// A SECTION is a Markdown heading at the shallowest level used (`#`, or `##`
/// when the AI started there), or a "Section:"/"Module:" line. A SUBSECTION
/// is a deeper heading, a bullet, a numbered item, a "1.2" line or an
/// indented line under a section. When the outline has no headings at all,
/// lines at the margin are sections and indented or "1.2" lines are their
/// subsections. A page count can follow any title. Blank lines, code fences
/// and chat ("Here is your outline:", "Let me know...") are skipped.
List<PageOutlineSection> parsePageOutline(String text) {
  final lines = [
    for (final l in text.split(RegExp(r'\r?\n')))
      if (l.trim().isNotEmpty && !_fence.hasMatch(l)) l.trimRight()
  ];
  var minDepth = 99;
  var hasSectionLabels = false;
  for (final l in lines) {
    final h = _heading.firstMatch(l.trim());
    if (h != null) minDepth = math.min(minDepth, h.group(1)!.length);
    if (_sectionLabel.hasMatch(l.trim())) hasSectionLabels = true;
  }
  final headed = minDepth != 99 || hasSectionLabels;

  final out = <PageOutlineSection>[];
  final explicit = <PageOutlineSection>{};
  PageOutlineSection? current;

  void section(String raw, {bool isExplicit = false}) {
    final (title, pages) = _titleAndPages(raw);
    if (title.isEmpty) return;
    current = PageOutlineSection(title, pages: pages);
    out.add(current!);
    if (isExplicit) explicit.add(current!);
  }

  void sub(String raw) {
    final (title, pages) = _titleAndPages(raw);
    if (title.isEmpty) return;
    // A subsection with nothing above it starts a section of its own, so a
    // flat list is not lost.
    if (current == null) {
      section(raw, isExplicit: true);
      return;
    }
    current!.subs.add(PageOutlineSub(title, pages: pages));
  }

  for (final raw in lines) {
    final indented = raw.startsWith(' ') || raw.startsWith('\t');
    final line = raw.trim();

    final h = _heading.firstMatch(line);
    if (h != null) {
      if (h.group(1)!.length <= minDepth) {
        section(h.group(2)!, isExplicit: true);
      } else {
        sub(h.group(2)!);
      }
      continue;
    }
    if (_subLabel.hasMatch(line)) {
      sub(line.replaceFirst(_subLabel, ''));
      continue;
    }
    if (_sectionLabel.hasMatch(line)) {
      section(line.replaceFirst(_sectionLabel, ''), isExplicit: true);
      continue;
    }
    final bullet = _bullet.firstMatch(line);
    final dotted = _dottedNumber.hasMatch(line);
    // Chat around the outline is a plain line at the margin that reads as a
    // sentence; a title, or anything in a list, does not.
    if (bullet == null && !dotted && !indented && _isChat(line)) continue;
    final body = bullet != null ? line.substring(bullet.end) : line;
    if (headed) {
      // Under headings, anything that is not one is a subsection.
      if (current != null) sub(body);
      continue;
    }
    if (indented || dotted) {
      sub(body);
    } else {
      section(line.endsWith(':') ? line.substring(0, line.length - 1) : body);
    }
  }

  // A plain line with nothing under it and no page count is the AI's
  // "Here is your plan:" that slipped through, not a section.
  return [
    for (final s in out)
      if (explicit.contains(s) || s.subs.isNotEmpty || s.pages != null) s
  ].take(maxOutlineSections).toList();
}

bool _isChat(String line) {
  final t = line.toLowerCase();
  if (RegExp(r'[.!]$').hasMatch(t) && t.split(' ').length > 4) return true;
  const openers = [
    'here is',
    "here's",
    'sure',
    'certainly',
    'let me know',
    'would you like',
    'do you want',
    'shall i',
  ];
  return openers.any(t.startsWith);
}

(String, int?) _titleAndPages(String raw) {
  var t = raw.trim();
  int? pages;
  final m = _pagesTail.firstMatch(t) ?? _bareCount.firstMatch(t);
  if (m != null) {
    pages = int.tryParse(m.group(1)!);
    t = t.substring(0, m.start);
  }
  // "Section 2: Ingestion" and "1. Ingestion" both become "Ingestion": the
  // app numbers the headings itself.
  t = _clean(t
      .replaceFirst(_sectionLabel, '')
      .replaceFirst(_subLabel, '')
      .replaceFirst(_leadNumber, ''));
  // Leftover separators from "Title | " or "Title - ".
  t = t.replaceAll(RegExp(r'[\s|:,;\-–—]+$'), '').trim();
  if (pages != null) pages = pages.clamp(1, maxSheetsPerSection);
  return (t, pages);
}

/// Trim, drop Markdown emphasis around the title (`**Intro**`), and keep a
/// title to a sensible length.
String _clean(String s) {
  var t = s.trim().replaceAll(RegExp(r'^[*_`]+|[*_`]+$'), '').trim();
  if (t.length > 120) t = t.substring(0, 120).trim();
  return t;
}

/// How many sheets a section gets, and on which of them (0-based within the
/// section) each subsection starts.
///
/// * No subsections: the section's own count, or 1.
/// * Subsections with counts (a missing one counts 1): each starts after the
///   pages of the one before, and the section is at least their total.
/// * Subsections without counts: spread evenly over the section's count
///   (one page each when the section gave none). With more subsections than
///   pages, several share a page.
({int sheets, List<int> subStarts}) sectionSheets(PageOutlineSection s) {
  final subs = s.subs.take(maxOutlineSubs).toList();
  if (subs.isEmpty) {
    return (
      sheets: (s.pages ?? 1).clamp(1, maxSheetsPerSection),
      subStarts: []
    );
  }
  if (subs.any((x) => x.pages != null)) {
    final starts = <int>[];
    var acc = 0;
    for (final x in subs) {
      starts.add(math.min(acc, maxSheetsPerSection - 1));
      acc += x.pages ?? 1;
    }
    final n = math.max(s.pages ?? 0, acc).clamp(1, maxSheetsPerSection);
    return (sheets: n, subStarts: starts);
  }
  final n = (s.pages ?? subs.length).clamp(1, maxSheetsPerSection);
  return (
    sheets: n,
    subStarts: [for (var i = 0; i < subs.length; i++) (i * n) ~/ subs.length],
  );
}

/// A heading to put on the page.
class PlannedHeading {
  const PlannedHeading({
    required this.level,
    required this.text,
    required this.sheet,
    required this.y,
  });

  /// 1 for a section, 2 for a subsection.
  final int level;

  /// The text box's Markdown: `# 2. Ingestion` or `## 2.1 Loading`.
  final String text;

  /// The sheet it sits on, counted from the top of the page.
  final int sheet;

  /// Page-space y of its top.
  final double y;
}

/// Where every heading of [sections] goes when the outline starts on sheet
/// [startSheet], and how many sheets it takes in all.
///
/// A section starts at the top of a sheet. Its subsections start on the
/// sheets [sectionSheets] gives them; when several share a sheet they are
/// spaced evenly down it, so each has room to write under. Sheet 0 starts
/// below the page title ([firstTop]); every other sheet starts [top] below
/// its edge and keeps [bottom] clear at its foot.
({List<PlannedHeading> headings, int sheets}) planPageOutline(
  List<PageOutlineSection> sections, {
  required int startSheet,
  required double sheetHeight,
  required double firstTop,
  double top = 64,
  double bottom = 120,
  int numberFrom = 1,
}) {
  const sectionGap = 64.0; // a section heading and the room under it
  final out = <PlannedHeading>[];
  var sheet = startSheet;
  var number = numberFrom;
  for (final s in sections) {
    final plan = sectionSheets(s);
    if (sheet - startSheet + plan.sheets > maxOutlineSheets) break;
    double topOf(int abs) => abs == 0 ? firstTop : abs * sheetHeight + top;
    final y0 = topOf(sheet);
    out.add(PlannedHeading(
        level: 1, text: '# $number. ${s.title}', sheet: sheet, y: y0));
    final subs = s.subs.take(maxOutlineSubs).toList();
    for (var k = 0; k < plan.sheets; k++) {
      final here = [
        for (var i = 0; i < subs.length; i++)
          if (plan.subStarts[i] == k) i
      ];
      if (here.isEmpty) continue;
      final abs = sheet + k;
      final from = k == 0 ? y0 + sectionGap : topOf(abs);
      final end = (abs + 1) * sheetHeight - bottom;
      final step = here.length > 1 ? (end - from) / here.length : 0.0;
      for (var j = 0; j < here.length; j++) {
        final i = here[j];
        out.add(PlannedHeading(
          level: 2,
          text: '## $number.${i + 1} ${subs[i].title}',
          sheet: abs,
          y: from + step * j,
        ));
      }
    }
    sheet += plan.sheets;
    number++;
  }
  return (headings: out, sheets: sheet - startSheet);
}

/// Something on the page, by its vertical extent. [user] is false for the
/// outline's own headings: a sheet that holds only a heading was planned, not
/// written on.
typedef OutlineItem = ({double top, double bottom, bool user});

/// The stretch of sheets from one heading's sheet to the sheet before the
/// next heading's.
class OutlineSegment {
  OutlineSegment(this.first, this.last);

  /// The sheet the heading is on.
  final int first;

  /// The last sheet before the next segment (or the end of the page).
  final int last;

  /// Whether anything was written in it.
  bool used = false;

  /// How far down the writing in it reaches, from the top of [first], in
  /// page units. More than a sheet's height once it runs onto a second sheet.
  double progress = 0;

  /// The blank sheets at its end, ascending: nothing at all is on them. Never
  /// includes [first], which holds the heading.
  final List<int> emptyTail = [];
}

/// Split a page into segments at the sheets in [starts] (ascending, distinct)
/// and measure each against [items]. [lastSheet] is the last sheet the page
/// has, so the final segment runs to it.
///
/// What belongs where is decided by the TOP of a thing, the rule every sheet
/// operation uses, so a stroke that crosses a page break counts with the
/// sheet it started on. For "is this sheet blank" the whole extent counts: a
/// sheet a long stroke merely passes through is not blank.
List<OutlineSegment> outlineSegments({
  required List<int> starts,
  required int lastSheet,
  required List<OutlineItem> items,
  required double sheetHeight,
}) {
  if (starts.isEmpty || sheetHeight <= 0) return const [];
  int sheetOf(double y) => math.max(0, (y / sheetHeight).floor());
  var end = math.max(lastSheet, starts.last);
  for (final it in items) {
    end = math.max(end, sheetOf(it.bottom));
  }
  final occupied = List<bool>.filled(end + 1, false);
  for (final it in items) {
    final a = sheetOf(it.top), b = math.max(a, sheetOf(it.bottom));
    for (var s = a; s <= b && s <= end; s++) {
      occupied[s] = true;
    }
  }
  final segs = [
    for (var j = 0; j < starts.length; j++)
      OutlineSegment(
          starts[j],
          j + 1 < starts.length
              ? starts[j + 1] - 1
              : math.max(starts[j], lastSheet)),
  ];
  for (final it in items) {
    if (!it.user) continue;
    final s = sheetOf(it.top);
    for (final seg in segs) {
      if (s < seg.first || s > seg.last) continue;
      seg.used = true;
      seg.progress =
          math.max(seg.progress, it.bottom - seg.first * sheetHeight);
      break;
    }
  }
  for (final seg in segs) {
    for (var s = seg.last; s > seg.first; s--) {
      if (s <= end && occupied[s]) break;
      seg.emptyTail.insert(0, s);
    }
  }
  return segs;
}

/// The first line of a heading box without its Markdown hashes.
String outlineTitleOf(String text) {
  final first = text.split('\n').first;
  return first.replaceFirst(RegExp(r'^\s*#{1,6}\s*'), '').trim();
}
