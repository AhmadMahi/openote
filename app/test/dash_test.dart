// Dashed and dotted lines: where the visible pieces of a drawn shape fall.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:openote/ink/dash.dart';

double _length(List<(double, double)> run) {
  var l = 0.0;
  for (var i = 1; i < run.length; i++) {
    final dx = run[i].$1 - run[i - 1].$1, dy = run[i].$2 - run[i - 1].$2;
    l += math.sqrt(dx * dx + dy * dy);
  }
  return l;
}

void main() {
  test('a dashed line is pieces of the dash length with gaps between', () {
    final runs = dashRuns([0, 100], [0, 0], 10, 5);
    // 10 on, 5 off, repeating over 100: dashes start at 0, 15, 30, ... 90.
    expect(runs.length, 7);
    for (final r in runs.take(6)) {
      expect(_length(r), closeTo(10, 1e-9));
    }
    expect(runs.first.first.$1, closeTo(0, 1e-9));
    expect(runs[1].first.$1, closeTo(15, 1e-9));
    expect(_length(runs.last), closeTo(10, 1e-9), reason: '90 to 100');
  });

  test('the pattern runs on through corners instead of restarting', () {
    // A 30 x 30 square, 20 on / 10 off: the second dash starts 30 along the
    // outline, which is the first corner, and turns it.
    final runs =
        dashRuns([0, 30, 30, 0, 0], [0, 0, 30, 30, 0], 20, 10);
    final turn = runs[1];
    expect(turn.first.$1, closeTo(30, 1e-9));
    expect(turn.first.$2, closeTo(0, 1e-9));
    expect(turn.last.$2, closeTo(20, 1e-9),
        reason: 'the dash continues 20 down the next side');
    final drawn = runs.fold<double>(0, (n, r) => n + _length(r));
    expect(drawn, closeTo(120 * 2 / 3, 1e-6),
        reason: 'two thirds of the outline is ink');
  });

  test('a dotted line is single points at the gap spacing', () {
    final runs = dashRuns([0, 50], [0, 0], 0, 10);
    expect(runs.length, 5, reason: 'dots at 0, 10, 20, 30, 40');
    for (var i = 0; i < runs.length; i++) {
      expect(runs[i].first.$1, closeTo(i * 10.0, 1e-9));
      expect(_length(runs[i]), closeTo(0, 1e-9));
    }
  });

  test('patterns scale with the line width and stay readable when thin', () {
    final thin = dashPattern('dashed', 0.5);
    final thick = dashPattern('dashed', 6);
    expect(thin.on, greaterThanOrEqualTo(8));
    expect(thick.on, greaterThan(thin.on));
    expect(dashPattern('dotted', 2).on, 0);
  });

  test('nothing to dash is nothing drawn, and unknown styles read as solid',
      () {
    expect(dashRuns(const [], const [], 10, 5), isEmpty);
    expect(lineStyleOf('dashed'), 'dashed');
    expect(lineStyleOf('wavy'), 'solid');
    expect(lineStyleOf(null), 'solid');
  });
}
