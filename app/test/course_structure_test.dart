// Import structure: read an outline, then build its notebooks and pages.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:openote/model/course_structure.dart';
import 'package:openote/model/models.dart';
import 'package:openote/state/app_state.dart';
import 'package:openote/store/repository.dart';

import 'support/sqlite.dart';

void main() {
  group('reading an outline', () {
    test('headings are notebooks, bullets are pages', () {
      final o = parseCourseStructure('''
# Week 1
- Day 1: Introduction
- Day 2: Prompting

# Week 2
- Day 3: Agents
''');
      expect([for (final n in o) n.title], ['Week 1', 'Week 2']);
      expect(o[0].pages, ['Day 1: Introduction', 'Day 2: Prompting']);
      expect(o[1].pages, ['Day 3: Agents']);
    });

    test('the other shapes an AI tends to answer in', () {
      final o = parseCourseStructure('''
Here is your structure:
```
Notebook: Foundations
1. What is an LLM
2) Tokens
Module 2:
  Retrieval basics
  * **Evaluation**
```
''');
      expect([for (final n in o) n.title], ['Foundations', 'Module 2'],
          reason: 'a chatty line with nothing under it is not a notebook');
      expect(o[0].pages, ['What is an LLM', 'Tokens']);
      expect(o[1].pages, ['Retrieval basics', 'Evaluation'],
          reason: 'indented lines are pages; emphasis is dropped');
    });

    test('an explicit heading with no pages is kept, to fill later', () {
      final o = parseCourseStructure('# Week 1\n- Day 1\n# Week 2');
      expect([for (final n in o) n.title], ['Week 1', 'Week 2']);
      expect(o[1].pages, isEmpty);
    });

    test('pages before any heading go into one notebook', () {
      final o = parseCourseStructure('- Session 1\n- Session 2');
      expect(o.single.title, 'Imported');
      expect(o.single.pages, ['Session 1', 'Session 2']);
    });

    test('underscores inside a name survive', () {
      expect(parseCourseStructure('# my_course\n- intro_to_ai').single.pages,
          ['intro_to_ai']);
    });

    test('nothing usable reads as nothing', () {
      expect(parseCourseStructure(''), isEmpty);
      expect(parseCourseStructure('\n  \n```\n```'), isEmpty);
    });

    test('the prompt asks for exactly the format the reader reads', () {
      expect(courseStructurePrompt, contains('# Notebook name'));
      expect(courseStructurePrompt, contains('- Page name'));
      expect(courseStructurePrompt.contains('—'), isFalse,
          reason: 'no em dashes in user-facing text');
    });
  });

  group('building it in a project', () {
    var haveSqlite = false;
    setUpAll(() => haveSqlite = initSqliteForTests());

    late Directory tmp;
    late Repository repo;
    late AppState app;

    setUp(() async {
      if (!haveSqlite) return;
      AppState.syncLogEnabled = false;
      tmp = Directory.systemTemp.createTempSync('onote_structure_');
      repo = await Repository.openAt(tmp);
      final nb = await repo.createNotebook('Course');
      app = AppState(repo)
        ..notebookId = nb.id
        ..spellCheckEnabled = false;
      app.reloadNodes();
      await app.selectPage(
          app.nodes.firstWhere((n) => n.kind == NodeKind.page).id);
      await app.flushSave();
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

    List<String> pagesIn(String notebook) {
      final s = app.nodes.firstWhere(
          (n) => n.kind == NodeKind.section && n.title == notebook);
      return [for (final p in app.pagesOf(s.id)) p.title];
    }

    test('makes every notebook and page, in order, and opens the first',
        () async {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      final made = await app.importStructure(parseCourseStructure('''
# Week 1
- Day 1
- Day 2
- Day 3
# Week 2
- Day 4
'''));
      expect(made.notebooks, 2);
      expect(made.pages, 4);
      expect(pagesIn('Week 1'), ['Day 1', 'Day 2', 'Day 3'],
          reason: 'pages keep the outline order');
      expect(pagesIn('Week 2'), ['Day 4']);
      expect(app.node(app.pageId!)?.title, 'Day 1',
          reason: 'you land on the first new page, ready to start');
      app.cancelPendingSave();
    });

    test('importing again adds only what is missing', () async {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      await app.importStructure(parseCourseStructure('# Week 1\n- Day 1'));
      final again = await app.importStructure(
          parseCourseStructure('# week 1\n- day 1\n- Day 2\n# Week 2\n- Day 3'));
      expect(again.notebooks, 1, reason: 'Week 1 already exists (any case)');
      expect(again.pages, 2, reason: 'Day 1 is already there');
      expect(pagesIn('Week 1'), ['Day 1', 'Day 2']);
      expect(
          app.nodes
              .where((n) => n.kind == NodeKind.section && n.title == 'Week 1')
              .length,
          1);
      app.cancelPendingSave();
    });
  });
}
