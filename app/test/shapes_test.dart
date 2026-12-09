// The shapes palette: the stroke builders turn a drag rectangle into pen
// strokes, and arming a shape switches to the Shapes tool.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'package:openote/ink/shape_snap.dart' show Offset2;
import 'package:openote/ink/shapes.dart';
import 'package:openote/state/app_state.dart';
import 'package:openote/store/repository.dart';

import 'support/sqlite.dart';

void main() {
  group('shape stroke builders', () {
    final from = Offset2(0, 0), to = Offset2(120, 90);

    test('every palette kind builds strokes from a drag rect', () {
      for (final kind in shapeKinds) {
        final strokes = shapeStrokes(kind,
            from: from, to: to, colorHex: '#2E9E5B', size: 2);
        expect(strokes, isNotEmpty, reason: '$kind should produce strokes');
        // The colour is carried through.
        expect(strokes.first.colorHex, '#2E9E5B');
      }
    });

    test('a cross is two separate strokes (the two diagonals)', () {
      final strokes =
          shapeStrokes('cross', from: from, to: to, colorHex: '#000', size: 2);
      expect(strokes.length, 2);
    });

    test('a tick keeps its shape however the drag is stretched', () {
      // Dragged long and flat, a tick used to flatten into a line; dragged
      // tall, a deep V. A symbol is sized by a drag, never stretched.
      ({double w, double h}) extent(List<dynamic> strokes) {
        final xs = [for (final s in strokes) ...(s.x as List<double>)];
        final ys = [for (final s in strokes) ...(s.y as List<double>)];
        double span(List<double> v) =>
            v.reduce((a, b) => a > b ? a : b) - v.reduce((a, b) => a < b ? a : b);
        return (w: span(xs), h: span(ys));
      }

      final flat = extent(shapeStrokes('check',
          from: Offset2(0, 0), to: Offset2(300, 20), colorHex: '#000', size: 2));
      final tall = extent(shapeStrokes('check',
          from: Offset2(0, 0), to: Offset2(20, 300), colorHex: '#000', size: 2));
      expect(flat.w / flat.h, closeTo(tall.w / tall.h, 0.01),
          reason: 'the same tick, whichever way it was dragged');
      expect(flat.w, greaterThan(150), reason: 'the drag still sets the size');
    });

    test('lines, boxes and rings still stretch to the drag', () {
      for (final kind in ['rectangle', 'line', 'circle', 'cloud']) {
        final s = shapeStrokes(kind,
            from: Offset2(0, 0), to: Offset2(300, 40), colorHex: '#000', size: 2);
        final xs = [for (final st in s) ...st.x];
        final ys = [for (final st in s) ...st.y];
        final w = xs.reduce((a, b) => a > b ? a : b) -
            xs.reduce((a, b) => a < b ? a : b);
        final h = ys.reduce((a, b) => a > b ? a : b) -
            ys.reduce((a, b) => a < b ? a : b);
        expect(w, greaterThan(h * 3), reason: '$kind follows a wide drag');
      }
    });

    test('a degenerate drag places nothing', () {
      final p = Offset2(10, 10);
      for (final kind in shapeKinds) {
        expect(shapeStrokes(kind, from: p, to: p, colorHex: '#000', size: 2),
            isEmpty,
            reason: '$kind from a zero drag');
      }
    });
  });

  group('the palette arms the Shapes tool', () {
    var haveSqlite = false;
    setUpAll(() => haveSqlite = initSqliteForTests());

    late Directory tmp;
    late Repository repo;
    late AppState app;

    setUp(() async {
      if (!haveSqlite) return;
      AppState.syncLogEnabled = false;
      tmp = Directory.systemTemp.createTempSync('onote_shapes_');
      repo = await Repository.openAt(tmp);
      final nb = await repo.createNotebook('S');
      app = AppState(repo)..notebookId = nb.id;
    });

    tearDown(() {
      if (!haveSqlite) return;
      app.cancelPendingSave();
      repo.dispose();
      try {
        tmp.deleteSync(recursive: true);
      } catch (_) {}
    });

    test('a click stamps the last dragged size, until the tool changes', () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.armShape('check');
      app.noteShapeDragSize(90);
      expect(app.shapeTapSize, 90);
      app.armShape('star'); // another shape is not another tool
      expect(app.shapeTapSize, 90);
      app.setTool(Tool.pen);
      expect(app.shapeTapSize, isNull);
    });

    test('a line style lasts the session; Settings sets where launches start',
        () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      expect(app.lineStyle, 'solid');
      app.setDefaultLineStyle('dotted');
      expect(app.lineStyle, 'dotted');
      expect(repo.getSetting('defaultLineStyle'), 'dotted');
      app.setLineStyle('dashed');
      expect(app.lineStyle, 'dashed');
      expect(app.defaultLineStyle, 'dotted');
      expect(repo.getSetting('defaultLineStyle'), 'dotted',
          reason: 'a pick from the toolbar is not saved as the default');
      app.setLineStyle('wavy');
      expect(app.lineStyle, 'solid', reason: 'unknown styles read as solid');
    });

    test('opening the palette arms the Shapes tool', () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      expect(app.shapesOpen, isFalse);
      app.toggleShapesOpen();
      expect(app.shapesOpen, isTrue);
      expect(app.tool, Tool.shape);
    });

    test('picking the cross arms it in red, the check in green', () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.armShape('cross', colorHex: 0xFFE5484D);
      expect(app.tool, Tool.shape);
      expect(app.shapeKind, 'cross');
      expect(app.shapeColorHex, 0xFFE5484D);

      app.armShape('check', colorHex: 0xFF2E9E5B);
      expect(app.shapeKind, 'check');
      expect(app.shapeColorHex, 0xFF2E9E5B);

      // A geometric shape keeps whatever colour is set.
      app.armShape('circle');
      expect(app.shapeKind, 'circle');
      expect(app.shapeColorHex, 0xFF2E9E5B);
    });

    test('one universal size, clamped', () {
      if (!haveSqlite) return markTestSkipped('sqlite unavailable');
      app.setShapeSize(72);
      expect(app.shapeSize, 72);
      app.setShapeSize(5); // below the floor
      expect(app.shapeSize, 24);
      app.setShapeSize(999); // above the ceiling
      expect(app.shapeSize, 160);
    });
  });
}
