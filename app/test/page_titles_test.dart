// A new page continues the series of the page before it.
import 'package:flutter_test/flutter_test.dart';

import 'package:openote/model/page_titles.dart';

void main() {
  final yesterday = DateTime(2026, 12, 8, 10).millisecondsSinceEpoch;
  final thisMorning = DateTime(2026, 12, 9, 9).millisecondsSinceEpoch;
  final morning = DateTime(2026, 12, 9, 11, 30);
  final afternoon = DateTime(2026, 12, 9, 14);
  final evening = DateTime(2026, 12, 9, 19);

  String next(String? prev, int? at, DateTime now,
          {List<String> taken = const []}) =>
      suggestNextPageTitle(
          previousTitle: prev, previousCreatedAt: at, now: now, taken: taken);

  group('on a later day the number goes up', () {
    test('Day 1 → Day 2', () {
      expect(next('Day 1', yesterday, afternoon), 'Day 2');
    });
    test('any title ending in a number', () {
      expect(next('Agentic Fundamentals 1', yesterday, afternoon),
          'Agentic Fundamentals 2');
      expect(next('Week 3 Day 9', yesterday, afternoon), 'Week 3 Day 10');
    });
    test('zero-padding is kept', () {
      expect(next('Lab 09', yesterday, afternoon), 'Lab 10');
    });
    test('a title with no number counts as 1', () {
      expect(next('Introduction', yesterday, afternoon), 'Introduction 2');
    });
    test('the time of day is dropped from the previous title', () {
      expect(next('Day 1 - Evening', yesterday, afternoon), 'Day 2');
      expect(next('Day 1 - Afternoon 2', yesterday, afternoon), 'Day 2');
    });
    test('a number already used is skipped', () {
      expect(next('Day 1', yesterday, afternoon, taken: ['Day 1', 'Day 2']),
          'Day 3');
    });
  });

  group('on the same day the time of day is added', () {
    test('forenoon, afternoon, evening', () {
      expect(next('Day 1', thisMorning, morning), 'Day 1 - Forenoon');
      expect(next('Day 1', thisMorning, afternoon), 'Day 1 - Afternoon');
      expect(next('Day 1', thisMorning, evening), 'Day 1 - Evening');
    });
    test('boundaries: noon is afternoon, five o\'clock is evening', () {
      expect(partOfDay(DateTime(2026, 1, 1, 11, 59)), 'Forenoon');
      expect(partOfDay(DateTime(2026, 1, 1, 12)), 'Afternoon');
      expect(partOfDay(DateTime(2026, 1, 1, 16, 59)), 'Afternoon');
      expect(partOfDay(DateTime(2026, 1, 1, 17)), 'Evening');
    });
    test('replaces, not stacks, a time of day', () {
      expect(next('Day 1 - Forenoon', thisMorning, afternoon),
          'Day 1 - Afternoon');
    });
    test('a second page in the same part of the day is numbered', () {
      expect(
          next('Day 1 - Afternoon', thisMorning, afternoon,
              taken: ['Day 1', 'Day 1 - Afternoon']),
          'Day 1 - Afternoon 2');
    });
  });

  group('nothing to continue', () {
    test('no previous page, or an untitled one, stays untitled', () {
      expect(next(null, null, afternoon), untitledPageTitle);
      expect(next('', thisMorning, afternoon), untitledPageTitle);
      expect(next('Untitled page', yesterday, afternoon), untitledPageTitle);
    });
  });
}
