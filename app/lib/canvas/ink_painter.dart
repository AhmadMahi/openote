import 'package:flutter/material.dart';
import 'package:perfect_freehand/perfect_freehand.dart';

import '../ink/dash.dart';
import '../model/models.dart';
import '../theme/onote_theme.dart';

Color colorFromHex(String hex) => Color(
    0xFF000000 | (int.tryParse(hex.replaceFirst('#', ''), radix: 16) ?? 0));

/// The colour a stroke is SHOWN in, given the theme it is shown on.
///
/// Black ink on a dark page and white ink on a light page are both invisible,
/// and both happen: the app has always written white when you drew "black"
/// in dark mode, so a notebook kept in dark mode is full of white strokes
/// that vanish the moment the theme is light. The stored colour is left
/// alone — exports, sync and the other theme all still see what was written —
/// and only the display swaps: near-black is drawn white on a dark page,
/// near-white is drawn black on a light one. Everything with a hue keeps it.
///
/// Thresholds are on relative luminance: `.06` catches every "black" a pen
/// palette ships (#000000, the warm #211F1B) and no navy; `.85` catches
/// white and the light greys and no highlighter yellow.
Color themedInk(Color c, {required bool dark}) {
  final l = c.computeLuminance();
  if (dark && l < .06) return OnoteColors.moon0;
  if (!dark && l > .85) return OnoteColors.graphite900;
  return c;
}

/// Renders strokes as pressure-responsive variable-width outlines
/// (Ink Data Spec §4 — the perfect-freehand pipeline).
///
/// A stroke whose brush colour is `"auto"` (no explicit colour chosen — e.g.
/// OneNote-imported ink with the default pen) renders in [autoColor], the
/// theme's default ink: dark on a light page, light on a dark page — the same
/// contract as default text colour. Explicitly-coloured strokes always keep
/// their colour.
class InkPainter extends CustomPainter {
  InkPainter(this.strokes,
      {this.wet,
      this.autoColor = const Color(0xFF211F1B),
      this.themeDark,
      super.repaint});
  final List<Stroke> strokes;
  final Stroke?
      wet; // in-progress stroke, drawn last (mutated between repaints)
  final Color autoColor;

  /// The theme the ink is shown on, for [themedInk]. Null leaves every
  /// stroke exactly its stored colour (exports, tests).
  final bool? themeDark;

  /// Tessellated outlines, attached to the **Stroke object itself**.
  ///
  /// Solving a stroke's variable-width outline (`getStroke`) is the expensive
  /// part of drawing ink, and it used to run for every visible stroke on every
  /// repaint. Because wet ink repaints once per stylus sample (100+/s), a page
  /// carrying a few hundred imported strokes re-solved all of them per sample —
  /// the dominant cost of inking on imported pages.
  ///
  /// Keyed by object identity rather than `Stroke.id` on purpose: stroke
  /// coordinates are page-absolute and are **mutated in place** when an ink
  /// block is dragged, so an id-keyed cache would hand back stale geometry.
  /// The canvas re-decodes strokes into fresh objects whenever a block's
  /// `updatedAt` changes, which invalidates these entries automatically. An
  /// [Expando] also holds its keys weakly, so nothing needs evicting.
  static final Expando<Path> _outlines = Expando<Path>('inkOutline');

  /// The dashes or dots of a dashed/dotted shape, cached the same way.
  static final Expando<Path> _dashed = Expando<Path>('inkDashed');

  @override
  void paint(Canvas canvas, Size size) {
    for (final s in strokes) {
      _paintStroke(canvas, s, cache: true);
    }
    // The wet stroke grows every sample — never cache it.
    if (wet != null) _paintStroke(canvas, wet!, cache: false);
  }

  void _paintStroke(Canvas canvas, Stroke s, {required bool cache}) {
    if (s.x.isEmpty) return;
    if (s.dash != 'solid') return _paintDashed(canvas, s, cache: cache);
    Path? path = cache ? _outlines[s] : null;
    if (path == null) {
      path = _outlinePath(s);
      if (path == null) return;
      if (cache) _outlines[s] = path;
    }
    var base = s.colorHex == 'auto' ? autoColor : colorFromHex(s.colorHex);
    // Pen only: a highlighter multiplies, and a white one is already nothing.
    if (themeDark != null && s.tool != 'highlighter') {
      base = themedInk(base, dark: themeDark!);
    }
    final paint = Paint()
      ..color = base.withValues(alpha: s.opacity)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    if (s.tool == 'highlighter') {
      paint.blendMode = BlendMode.multiply;
    }
    canvas.drawPath(path, paint);
  }

  /// A dashed or dotted shape: an even line cut into dashes, or a row of dots.
  /// Shapes have no pressure to express, so they skip the freehand outline.
  void _paintDashed(Canvas canvas, Stroke s, {required bool cache}) {
    final width = s.size * (s.tool == 'highlighter' ? 3 : 1);
    var path = cache ? _dashed[s] : null;
    if (path == null) {
      path = dashedInkPath(s.x, s.y, s.dash, width);
      if (cache) _dashed[s] = path;
    }
    var base = s.colorHex == 'auto' ? autoColor : colorFromHex(s.colorHex);
    if (themeDark != null && s.tool != 'highlighter') {
      base = themedInk(base, dark: themeDark!);
    }
    final paint = Paint()
      ..color = base.withValues(alpha: s.opacity)
      ..isAntiAlias = true;
    if (s.dash == 'dotted') {
      paint.style = PaintingStyle.fill;
    } else {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
    }
    if (s.tool == 'highlighter') paint.blendMode = BlendMode.multiply;
    canvas.drawPath(path, paint);
  }

  /// Solve one stroke's variable-width outline into a fillable path.
  Path? _outlinePath(Stroke s) {
    final hasPressure = s.p.isNotEmpty;
    final points = [
      for (var i = 0; i < s.x.length; i++)
        PointVector(s.x[i], s.y[i], hasPressure ? s.p[i] : 0.5),
    ];
    final outline = getStroke(
      points,
      options: StrokeOptions(
        size: s.size * (s.tool == 'highlighter' ? 3 : 1),
        // A sharp shape (a rectangle) wants no width taper and, above all, no
        // corner rounding — streamline and smoothing are what bevel a corner.
        thinning: s.sharp ? 0.0 : (s.tool == 'highlighter' ? 0.0 : 0.6),
        smoothing: s.sharp ? 0.0 : 0.5,
        streamline: s.sharp ? 0.0 : 0.5,
        simulatePressure: !hasPressure,
      ),
    );
    if (outline.isEmpty) return null;
    // Use dx/dy: getStroke's outline points are Offsets in some
    // perfect_freehand versions and PointVectors (an Offset subclass) in
    // others — dx/dy is the API that exists in both.
    final path = Path()..moveTo(outline.first.dx, outline.first.dy);
    for (final pt in outline.skip(1)) {
      path.lineTo(pt.dx, pt.dy);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(covariant InkPainter old) =>
      old.wet != wet ||
      old.autoColor != autoColor ||
      old.themeDark != themeDark ||
      !_sameStrokes(old.strokes, strokes);

  /// Are these the same Stroke objects in the same order?
  ///
  /// Every stroke is compared, not just the ends. Checking only the first and
  /// last was enough while any edit re-decoded its whole block into fresh
  /// objects; now that an edit keeps the objects it did not touch (so their
  /// solved outlines survive), a change in the middle of the list — one stroke
  /// trimmed by the eraser, say — leaves both ends and the length alone. A
  /// pointer comparison per stroke is nothing next to painting them.
  static bool _sameStrokes(List<Stroke> a, List<Stroke> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }
}

/// The visible pieces of a dashed or dotted line, [width] wide, as one path:
/// open polylines to stroke for 'dashed', round dots to fill for 'dotted'.
///
/// [toScreen] maps page points for a painter that draws in screen space (the
/// drag preview); the dashes are still measured in page units, so the preview
/// shows exactly the dashes that will be committed. [scale] sizes the dots to
/// match.
Path dashedInkPath(List<double> xs, List<double> ys, String style, double width,
    {Offset Function(double x, double y)? toScreen, double scale = 1}) {
  final pattern = dashPattern(style, width);
  Offset at((double, double) p) =>
      toScreen == null ? Offset(p.$1, p.$2) : toScreen(p.$1, p.$2);
  final path = Path();
  final dotted = style == 'dotted';
  for (final run in dashRuns(xs, ys, pattern.on, pattern.off)) {
    if (dotted) {
      path.addOval(
          Rect.fromCircle(center: at(run.first), radius: width * scale / 2));
    } else if (run.length >= 2) {
      final a = at(run.first);
      path.moveTo(a.dx, a.dy);
      for (final p in run.skip(1)) {
        final o = at(p);
        path.lineTo(o.dx, o.dy);
      }
    }
  }
  return path;
}
