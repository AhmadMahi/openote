import 'dart:math' as math;

import '../ink/shape_snap.dart' show Offset2;
import '../model/models.dart';

/// Build the strokes for an arrow from [from] to [to].
///
/// THREE strokes, not one. An arrow is a shaft and two barbs, and a single
/// polyline that doubled back on itself would be rendered by a variable-width
/// ink engine as a shape with a pinch where it reverses — visible, and wrong.
/// Three strokes in the same ink block erase, lasso and recolour together
/// because everything that acts on ink acts on a block's strokes.
///
/// The head is on the end you FINISH at, which is the end your hand is at
/// when you let go: an arrow points where you were going.
///
/// **Drawn as an object, not as handwriting.** All three strokes are `sharp`:
/// an even width with no freehand taper, smoothing or streamline. The old
/// arrow went through the pen's freehand model, which tapered each piece and
/// pulled the two short barbs back from their end — so the head never quite
/// reached its own tip and the whole thing looked hand-drawn and lopsided.
/// Now the barbs land exactly on the tip and the head is an even, open
/// chevron in the shaft's weight.
///
/// [dash] styles the SHAFT ('solid', 'dashed', 'dotted'); the head is always
/// solid, so a dashed arrow still points clearly.
List<Stroke> arrowStrokes({
  required Offset2 from,
  required Offset2 to,
  required String colorHex,
  required double size,
  String dash = 'solid',
}) {
  final dx = to.x - from.x, dy = to.y - from.y;
  final len = math.sqrt(dx * dx + dy * dy);
  if (len < 1) return const [];

  // The head grows with the line's weight, so a bold arrow gets a bold head
  // and a long one is not handed a giant head; it never takes more than a
  // third of a short arrow, or the head would outgrow its shaft.
  final head = math.min(len / 3, 10 + size * 3.2);
  const spread = 0.48; // ~27.5° each side: a clear, open head
  final angle = math.atan2(dy, dx);
  Offset2 barb(double a) => Offset2(
        to.x - head * math.cos(angle + a),
        to.y - head * math.sin(angle + a),
      );

  // Points every few units along each piece: the eraser and lasso look at
  // points, so a piece with only its two ends could not be touched in the
  // middle.
  List<Offset2> along(Offset2 a, Offset2 b) {
    final l = math.sqrt((b.x - a.x) * (b.x - a.x) + (b.y - a.y) * (b.y - a.y));
    final n = math.max(2, (l / 6).ceil());
    return [
      for (var i = 0; i <= n; i++)
        Offset2(a.x + (b.x - a.x) * i / n, a.y + (b.y - a.y) * i / n)
    ];
  }

  Stroke line(List<Offset2> pts, {String style = 'solid'}) => Stroke(
        tool: 'pen',
        colorHex: colorHex,
        size: size,
        sharp: true,
        dash: style,
        x: [for (final p in pts) p.x],
        y: [for (final p in pts) p.y],
        // Flat pressure: an arrow is a drawn object, not a gesture.
        p: List<double>.filled(pts.length, 0.6),
        t: [for (var i = 0; i < pts.length; i++) i * 4],
      );

  return [
    line(along(from, to), style: dash),
    line(along(barb(spread), to)),
    line(along(barb(-spread), to)),
  ];
}
