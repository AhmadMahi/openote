// Page outline (experimental): one paged page laid out as numbered sections
// and subsections with pages planned for each, a contents panel to jump
// between them, a + on each page break, and the blank pages a finished
// section did not need removed once the next section holds about a page.
import 'dart:io';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:openote/canvas/page_canvas.dart';
import 'package:openote/model/models.dart';
import 'package:openote/model/page_outline.dart';
import 'package:openote/state/app_state.dart';
import 'package:openote/store/repository.dart';
import 'package:openote/ui/page_outline_panel.dart';

import 'support/sqlite.dart';

const _rag = '''
# What RAG is | 2 pages
## Why models need context
## The pipeline at a glance

# Ingestion | 3 pages
## Loading
## Chunking
## Embeddings
''';

void main() {
  group('reading an outline', () {
    test('the prompt format: sections, page counts, subsections', () {
      final o = parsePageOutline(_rag);
      expect([for (final s in o) s.title], ['What RAG is', 'Ingestion']);
      expect([for (final s in o) s.pages], [2, 3]);
      expect([for (final x in o[1].subs) x.title],
          ['Loading', 'Chunking', 'Embeddings']);
    });

    test('the other shapes an AI tends to answer in', () {
      final o = parsePageOutline('''
Here is your outline:
```markdown
## Section 1: Introduction (2 pages)
### 1.1 What is retrieval?
### 1.2 Why do models need retrieval at all?
## 2. Ingestion - 3 pp
- Loading documents | 1 page
- **Chunking**
## Evaluation [2]
```
Let me know if you want any changes to the page counts.
''');
      expect([for (final s in o) s.title],
          ['Introduction', 'Ingestion', 'Evaluation']);
      expect([for (final s in o) s.pages], [2, 3, 2]);
      expect([
        for (final x in o[0].subs) x.title
      ], [
        'What is retrieval?',
        'Why do models need retrieval at all?'
      ], reason: 'a question is a title, not chat');
      expect(o[1].subs.first.title, 'Loading documents');
      expect(o[1].subs.first.pages, 1);
      expect(o[1].subs[1].title, 'Chunking');
    });

    test('a flat numbered list with indented subsections', () {
      final o = parsePageOutline('''
1. Foundations (2 pages)
   - Tokens
   - Context windows
2. 2024 roadmap
   - Agents
''');
      expect([for (final s in o) s.title], ['Foundations', '2024 roadmap'],
          reason: 'a number that is part of the title stays');
      expect(o[0].pages, 2);
      expect(o[0].subs.length, 2);
      expect(o[1].pages, isNull);
    });

    test('nothing recognisable gives nothing', () {
      expect(parsePageOutline(''), isEmpty);
      expect(parsePageOutline('Sure! Here is a plan for you.'), isEmpty);
    });

    test('the prompt uses no em dashes', () {
      expect(pageOutlinePrompt.contains('—'), isFalse);
    });
  });

  group('planning the pages', () {
    test('a section without subsections takes its count, or one', () {
      expect(sectionSheets(PageOutlineSection('A', pages: 3)).sheets, 3);
      expect(sectionSheets(PageOutlineSection('A')).sheets, 1);
    });

    test('subsections spread over the pages, sharing when there are more', () {
      final s = PageOutlineSection('A', pages: 2)
        ..subs.addAll(const [
          PageOutlineSub('x'),
          PageOutlineSub('y'),
          PageOutlineSub('z'),
        ]);
      final p = sectionSheets(s);
      expect(p.sheets, 2);
      expect(p.subStarts, [0, 0, 1]);
    });

    test('subsections with their own counts follow one another', () {
      final s = PageOutlineSection('A')
        ..subs.addAll(const [
          PageOutlineSub('x', pages: 1),
          PageOutlineSub('y', pages: 2),
        ]);
      final p = sectionSheets(s);
      expect(p.sheets, 3);
      expect(p.subStarts, [0, 1]);
    });

    test('headings land on the right sheets, numbered', () {
      const h = 1000.0;
      final plan = planPageOutline(parsePageOutline(_rag),
          startSheet: 0, sheetHeight: h, firstTop: 92, top: 64, bottom: 120);
      expect(plan.sheets, 5);
      final texts = [for (final x in plan.headings) x.text];
      expect(texts, [
        '# 1. What RAG is',
        '## 1.1 Why models need context',
        '## 1.2 The pipeline at a glance',
        '# 2. Ingestion',
        '## 2.1 Loading',
        '## 2.2 Chunking',
        '## 2.3 Embeddings',
      ]);
      final sheets = [for (final x in plan.headings) x.sheet];
      expect(sheets, [0, 0, 1, 2, 2, 3, 4]);
      expect(plan.headings[0].y, 92, reason: 'below the page title');
      expect(plan.headings[1].y, 92 + 64, reason: 'under its section');
      expect(plan.headings[3].y, 2 * h + 64, reason: 'a new page');
    });

    test('numbering carries on after sections already on the page', () {
      final plan = planPageOutline([PageOutlineSection('Wrap up')],
          startSheet: 4, sheetHeight: 1000, firstTop: 92, numberFrom: 3);
      expect(plan.headings.single.text, '# 3. Wrap up');
      expect(plan.headings.single.sheet, 4);
    });
  });

  group('measuring a written page', () {
    test('used, progress and the blank tail of each segment', () {
      const h = 1000.0;
      final segs = outlineSegments(
        starts: [0, 3],
        lastSheet: 4,
        sheetHeight: h,
        items: [
          (top: 92, bottom: 130, user: false), // heading A
          (top: 200, bottom: 400, user: true), // writing in A
          (top: 3064, bottom: 3100, user: false), // heading B
          (top: 3150, bottom: 3700, user: true), // writing in B
        ],
      );
      expect(segs[0].used, isTrue);
      expect(segs[0].emptyTail, [1, 2]);
      expect(segs[1].progress, closeTo(700, 0.01));
      expect(segs[1].emptyTail, [4]);
    });

    test('a stroke across a page break keeps both sheets', () {
      final segs = outlineSegments(
        starts: [0, 3],
        lastSheet: 3,
        sheetHeight: 1000,
        items: [
          (top: 300, bottom: 1500, user: true),
        ],
      );
      expect(segs[0].emptyTail, [2], reason: 'sheet 1 is not blank');
    });
  });

  group('on a page', () {
    var haveSqlite = false;
    setUpAll(() => haveSqlite = initSqliteForTests());

    late Repository repo;
    late Directory tmp;
    late AppState app;
    late double h;

    setUp(() async {
      if (!haveSqlite) return;
      AppState.syncLogEnabled = false;
      tmp = Directory.systemTemp.createTempSync('onote_outline_');
      repo = await Repository.openAt(tmp);
      final nb = await repo.createNotebook('Lessons');
      app = AppState(repo)
        ..notebookId = nb.id
        ..spellCheckEnabled = false;
      app.reloadNodes();
      await app
          .selectPage(app.nodes.firstWhere((n) => n.kind == NodeKind.page).id);
      app.pageProps.layout = 'paged';
      app.pageProps.paperSize = 'A4';
      app.blocks = [];
      app.pageOutlineEnabled = true;
      h = app.pageProps.paper.height;
    });

    tearDown(() {
      AppState.syncLogEnabled = true;
      if (!haveSqlite) return;
      app.cancelPendingSave();
      repo.dispose();
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    Block headingNamed(String start) => app.blocks.firstWhere((b) =>
        (b.content['text'] as String? ?? '').startsWith(start) &&
        AppState.outlineLevelOf(b) != null);

    Block image(double y, double height) {
      final b = Block(type: BlockType.image, x: 100, y: y, w: 200, h: height);
      app.blocks.add(b);
      return b;
    }

    test('lays the headings out and keeps the planned pages', () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      final made = app.importPageOutline(parsePageOutline(_rag));
      expect(made.sections, 2);
      expect(made.subsections, 5);
      expect(made.sheets, 5);
      final entries = app.outlineHeadings();
      expect([for (final e in entries) e.title].first, '1. What RAG is');
      expect([for (final e in entries) e.level], [1, 2, 2, 1, 2, 2, 2]);
      expect(entries[3].sheet, 2);
      expect(app.sheetCount + app.pageProps.addedSheets, 5,
          reason: 'the last section has its two blank pages too');
    });

    test('an open-canvas page becomes pages', () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.pageProps.layout = 'canvas';
      app.importPageOutline(parsePageOutline('# Intro | 2 pages'));
      expect(app.pageProps.isPaged, isTrue);
    });

    test('on a page with writing, the outline starts on the next page', () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.importPageOutline(parsePageOutline('# Intro'));
      image(h + 200, 100); // something on page 2
      app.importPageOutline(parsePageOutline('# Wrap up'));
      final wrap = headingNamed('# 2. Wrap up');
      expect((wrap.y / h).floor(), 2);
    });

    test('jumping to a section scrolls to its page', () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.importPageOutline(parsePageOutline(_rag));
      app.goToOutlineHeading(headingNamed('# 2.').id);
      expect(app.canvas.topPageY, closeTo(2 * h, 0.5));
    });

    group('tidying blank pages', () {
      setUp(() {
        if (!haveSqlite) return;
        app.importPageOutline(parsePageOutline('# A | 3 pages\n# B | 2 pages'));
      });

      test('writing a page into B removes the pages A did not use', () {
        if (!haveSqlite) return markTestSkipped('sqlite unavailable');
        final inA = image(AppState.contentTop + 100, 200);
        final b = headingNamed('# 2. B');
        expect((b.y / h).floor(), 3);
        final inB = image(3 * h + 150, 0.6 * h);
        expect(app.trimOutlineSheets(), 2);
        expect((b.y / h).floor(), 1, reason: 'B now follows A directly');
        expect(inB.y, closeTo(h + 150, 0.01), reason: 'its writing came too');
        expect(inA.y, AppState.contentTop + 100, reason: 'A did not move');
        expect(app.sheetCount + app.pageProps.addedSheets, 3,
            reason: "B kept its own planned pages");
      });

      test('ink is moved by its points', () {
        if (!haveSqlite) return markTestSkipped('sqlite unavailable');
        image(AppState.contentTop + 100, 200);
        final top = 3 * h + 150, bottom = 3 * h + 0.8 * h;
        final ink = Block(
            type: BlockType.ink,
            x: 100,
            y: top,
            w: 10,
            h: bottom - top,
            content: {
              'strokes': [
                Stroke(
                  tool: 'pen',
                  colorHex: '#000000',
                  size: 2,
                  x: [100, 110],
                  y: [top, bottom],
                  p: [0.5, 0.5],
                ).toJson(),
              ],
            });
        app.blocks.add(ink);
        expect(app.trimOutlineSheets(), 2);
        final ys = ((ink.content['strokes'] as List).first as Map)['y'] as List;
        expect((ys.first as num).toDouble(), closeTo(top - 2 * h, 0.01));
        expect(ink.y, closeTo(top - 2 * h, 0.01));
      });

      test('a quick note in B is not enough', () {
        if (!haveSqlite) return markTestSkipped('sqlite unavailable');
        image(AppState.contentTop + 100, 200);
        image(3 * h + 150, 100);
        expect(app.trimOutlineSheets(), 0);
      });

      test('a section never written in keeps its pages', () {
        if (!haveSqlite) return markTestSkipped('sqlite unavailable');
        image(3 * h + 150, 0.6 * h);
        expect(app.trimOutlineSheets(), 0);
      });

      test('a page added with + is not removed by writing elsewhere', () {
        if (!haveSqlite) return markTestSkipped('sqlite unavailable');
        image(AppState.contentTop + 100, 200);
        image(3 * h + 150, 0.6 * h);
        expect(app.trimOutlineSheets(), 2);
        final b = headingNamed('# 2. B');
        app.insertSheet(1); // + after page 1, back into A
        expect((b.y / h).floor(), 2);
        image(2 * h + 0.7 * h, 100); // more writing in B
        expect(app.trimOutlineSheets(), 0,
            reason: 'A was tidied once already; the page you added stays');
        expect((b.y / h).floor(), 2);
      });

      test('adding a page to A on its own removes nothing', () {
        if (!haveSqlite) return markTestSkipped('sqlite unavailable');
        image(AppState.contentTop + 100, 200);
        image(3 * h + 150, 0.6 * h);
        // As if the page had just been opened with this already written.
        app.setPageOutlineEnabled(true);
        app.insertSheet(1);
        expect(app.trimOutlineSheets(), 0, reason: 'B did not grow');
        expect((headingNamed('# 2. B').y / h).floor(), 4);
      });

      test('undo brings the pages back, and they stay back', () {
        if (!haveSqlite) return markTestSkipped('sqlite unavailable');
        image(AppState.contentTop + 100, 200);
        app.pushUndo(); // what committing the next stroke does
        image(3 * h + 150, 0.6 * h);
        expect(app.trimOutlineSheets(), 2);
        app.undo();
        expect((headingNamed('# 2. B').y / h).floor(), 3,
            reason: 'the pages are back');
        image(3 * h + 150, 0.7 * h);
        expect(app.trimOutlineSheets(), 0,
            reason: 'nothing is tidied again until the next edit');
      });

      test('off in Settings, nothing is touched', () {
        if (!haveSqlite) return markTestSkipped('sqlite unavailable');
        app.setPageOutlineEnabled(false);
        image(AppState.contentTop + 100, 200);
        image(3 * h + 150, 0.6 * h);
        expect(app.trimOutlineSheets(), 0);
      });
    });
  });

  group('on screen', () {
    var haveSqlite = false;
    setUpAll(() => haveSqlite = initSqliteForTests());

    late Repository repo;
    late Directory tmp;
    late AppState app;

    setUp(() async {
      if (!haveSqlite) return;
      AppState.syncLogEnabled = false;
      tmp = Directory.systemTemp.createTempSync('onote_outline_ui_');
      repo = await Repository.openAt(tmp);
      final nb = await repo.createNotebook('Lessons');
      app = AppState(repo)
        ..notebookId = nb.id
        ..spellCheckEnabled = false;
      app.reloadNodes();
      await app
          .selectPage(app.nodes.firstWhere((n) => n.kind == NodeKind.page).id);
    });

    tearDown(() {
      AppState.syncLogEnabled = true;
      if (!haveSqlite) return;
      app.cancelPendingSave();
      repo.dispose();
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    Future<void> pump(WidgetTester t) async {
      await t.pumpWidget(MaterialApp(
        home: Scaffold(
          body:
              SizedBox(width: 900, height: 700, child: PageCanvas(state: app)),
        ),
      ));
      await t.pump();
      await t.pump();
    }

    testWidgets('the contents list jumps to a section', (t) async {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.pageProps.layout = 'paged';
      app.blocks = [];
      app.pageOutlineEnabled = true;
      app.importPageOutline(parsePageOutline(_rag));
      app.outlinePanelOpen = true;
      await pump(t);
      Finder inPanel(String text) => find.descendant(
          of: find.byType(PageOutlinePanel), matching: find.text(text));
      expect(inPanel('Contents'), findsOneWidget);
      expect(inPanel('1.1 Why models need context'), findsOneWidget);
      await t.tap(inPanel('2. Ingestion'));
      await t.pump();
      final h = app.pageProps.paper.height;
      expect(app.canvas.topPageY, closeTo(2 * h, 1));
      app.cancelPendingSave();
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('the + on a page break adds a page, and draws nothing',
        (t) async {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.pageProps.layout = 'paged';
      app.blocks = [];
      app.pageOutlineEnabled = true;
      app.importPageOutline(parsePageOutline(_rag));
      app.setTool(Tool.pen);
      await pump(t);
      final h = app.pageProps.paper.height;
      app.canvas.scrollToPageY(h - 300);
      await t.pump();
      final add = find.byTooltip('Add a page after page 1');
      expect(add, findsOneWidget);
      final before = app.outlineHeadings()[2].y;
      final g =
          await t.startGesture(t.getCenter(add), kind: PointerDeviceKind.mouse);
      await g.up();
      await t.pump();
      expect(app.outlineHeadings()[2].y, closeTo(before + h, 0.01),
          reason: 'everything from page 2 moved down a page');
      expect(app.blocks.where((b) => b.type == BlockType.ink), isEmpty,
          reason: 'the pen did not draw under the button');
      app.cancelPendingSave();
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('off in Settings, no Contents button and no +', (t) async {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.pageProps.layout = 'paged';
      app.pageOutlineEnabled = false;
      await pump(t);
      final h = app.pageProps.paper.height;
      app.canvas.scrollToPageY(h - 300);
      await t.pump();
      expect(find.byTooltip('Add a page after page 1'), findsNothing);
      app.cancelPendingSave();
      await t.pump(const Duration(seconds: 3));
    });
  });
}
