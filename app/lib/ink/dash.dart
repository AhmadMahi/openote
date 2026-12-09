/// Dashed and dotted lines for drawn shapes — the Arrow and Rectangle tools'
/// line style.
///
/// The style is stored ON the stroke ([Stroke.dash]) rather than baked into it
/// as separate pieces, so a dashed rectangle is still one stroke: the eraser,
/// lasso, recolour and undo treat it whole, and how dashes look can change
/// later without rewriting anyone's notes. Every renderer — the canvas, the
/// drag preview and the PDF export — cuts the stroke's line into its visible
/// pieces with [dashRuns], so they all agree on where each dash falls.
library;

import 'dart:math' as math;

/// The line styles, in the order a picker offers them.
const lineStyles = <String>['solid', 'dashed', 'dotted'];

/// What a picker calls [style].
String lineStyleLabel(String style) => switch (style) {
      'dashed' => 'Dashed',
      'dotted' => 'Dotted',
      _ => 'Solid',
    };

/// [v] if it names a line style, else 'solid' — for values read from disk.
String lineStyleOf(Object? v) =>
    (v is String && lineStyles.contains(v)) ? v : 'solid';

/// The on/off lengths, in page units, of [style] for a line [width] wide.
///
/// Both scale with the width, so a heavy dashed line keeps the same rhythm as
/// a light one. Dotted is all gaps: each "on" is a single point, drawn as a
/// round dot the width of the line.
({double on, double off}) dashPattern(String style, double width) {
  final w = math.max(width, 1.0);
  return style == 'dotted'
      ? (on: 0.0, off: math.max(w * 2.6, 5.0))
      : (on: math.max(w * 4.0, 8.0), off: math.max(w * 2.6, 5.0));
}

/// The visible pieces of the polyline [xs]/[ys] under an [on]/[off] pattern.
///
/// Each piece is a list of points to draw as one connected line — or a single
/// point when [on] is zero, which is a dot. The pattern runs on unbroken along
/// the whole line, through its corners, so a dashed rectangle does not restart
/// at each corner.
List<List<(double, double)>> dashRuns(
    List<double> xs, List<double> ys, double on, double off) {
  final out = <List<(double, double)>>[];
  final n = math.min(xs.length, ys.length);
  if (n == 0) return out;
  if (off <= 0) {
    out.add([for (var i = 0; i < n; i++) (xs[i], ys[i])]);
    return out;
  }
  var drawing = true;
  var left = on; // length left in the current phase
  var run = <(double, double)>[(xs[0], ys[0])];
  for (var i = 1; i < n; i++) {
    var ax = xs[i - 1], ay = ys[i - 1];
    final bx = xs[i], by = ys[i];
    var seg = math.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
    while (true) {
      if (left >= seg) {
        // The rest of this segment is in the current phase.
        left -= seg;
        if (drawing) run.add((bx, by));
        break;
      }
      // The phase ends inside this segment: cut it there.
      final t = seg == 0 ? 0.0 : left / seg;
      final mx = ax + (bx - ax) * t, my = ay + (by - ay) * t;
      if (drawing) {
        run.add((mx, my));
        out.add(run);
      } else {
        run = [(mx, my)];
      }
      drawing = !drawing;
      seg -= left;
      ax = mx;
      ay = my;
      left = drawing ? on : off;
    }
  }
  if (drawing) out.add(run);
  return out;
}
