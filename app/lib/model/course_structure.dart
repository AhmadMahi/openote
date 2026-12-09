/// A course outline to build in one go — notebooks, each with its pages — so
/// the sections are already there before the first session starts.
///
/// The outline is plain text, written by any AI from [courseStructurePrompt]
/// or by hand, and read leniently by [parseCourseStructure]: a heading is a
/// notebook, a bullet under it is a page.
library;

/// One notebook of an outline, with its pages in order.
class OutlineNotebook {
  OutlineNotebook(this.title);
  final String title;
  final List<String> pages = [];
}

/// The prompt to paste into any AI. Kept here, apart from the parser and the
/// screen that offers it, so its wording can change without touching either.
const courseStructurePrompt = '''
I am setting up a course in my note-taking app and need its structure.

Course: [describe the course, or paste the syllabus]
Length: [for example: 10 sessions, or 4 weeks with 3 sessions each]
Name the pages by: [topic, or day: Day 1, Day 2, ...]

Reply with ONLY the structure, in exactly this format and nothing else:

# Notebook name
- Page name
- Page name

# Next notebook name
- Page name

Rules:
- A notebook is a module, week or unit. A page is one session or topic.
- Keep every name short, under 60 characters.
- No descriptions, no explanations, no extra text before or after.
''';

/// Notebook name for pages that appear before any heading.
const _looseNotebook = 'Imported';

final _bullet = RegExp(r'^(?:[-*+•▪◦‣]|\d+[.)])\s+');
final _notebookLabel =
    RegExp(r'^(?:notebook|section)\s*[:\-]\s*', caseSensitive: false);
final _pageLabel = RegExp(r'^page\s*[:\-]\s*', caseSensitive: false);

/// Read an outline. A line is a NOTEBOOK when it is a Markdown heading
/// (`# Week 1`), starts with "Notebook:", ends with a colon, or is a plain line
/// at the left margin; it is a PAGE when it is a bullet or numbered item
/// (`- Day 1`, `1. Intro`), starts with "Page:", or is indented. Blank lines and
/// code fences are skipped. A heading or "Notebook:" with no pages under it
/// is kept, as an empty notebook to fill later; a plain line with no pages is
/// dropped, because that is what an AI's "Here is your structure:" looks like.
List<OutlineNotebook> parseCourseStructure(String text) {
  final out = <OutlineNotebook>[];
  final explicit = <OutlineNotebook>{};
  OutlineNotebook? current;

  OutlineNotebook notebook(String title, {bool isExplicit = false}) {
    final n = OutlineNotebook(title);
    out.add(n);
    if (isExplicit) explicit.add(n);
    return n;
  }

  for (final raw in text.split(RegExp(r'\r?\n'))) {
    if (raw.trim().isEmpty || raw.trim().startsWith('```')) continue;
    final indented = raw.startsWith(' ') || raw.startsWith('\t');
    var line = raw.trim();

    if (line.startsWith('#')) {
      final title = _clean(line.replaceFirst(RegExp(r'^#+\s*'), ''));
      if (title.isNotEmpty) current = notebook(title, isExplicit: true);
      continue;
    }
    if (_notebookLabel.hasMatch(line)) {
      final title = _clean(line.replaceFirst(_notebookLabel, ''));
      if (title.isNotEmpty) current = notebook(title, isExplicit: true);
      continue;
    }

    final bullet = _bullet.firstMatch(line);
    final isPage = bullet != null || _pageLabel.hasMatch(line) || indented;
    if (!isPage) {
      // A plain line at the margin, with or without a trailing colon.
      final title = _clean(line.endsWith(':')
          ? line.substring(0, line.length - 1)
          : line);
      if (title.isNotEmpty) current = notebook(title);
      continue;
    }

    if (bullet != null) line = line.substring(bullet.end);
    line = _clean(line.replaceFirst(_pageLabel, ''));
    if (line.isEmpty) continue;
    (current ??= notebook(_looseNotebook)).pages.add(line);
  }
  return [
    for (final n in out)
      if (n.pages.isNotEmpty || explicit.contains(n)) n
  ];
}

/// Trim, drop Markdown emphasis around the name (`**Day 1**`), and keep a name
/// to a sensible length. Underscores inside a name are left alone.
String _clean(String s) {
  var t = s.trim().replaceAll(RegExp(r'^[*_`]+|[*_`]+$'), '').trim();
  if (t.length > 120) t = t.substring(0, 120).trim();
  return t;
}
