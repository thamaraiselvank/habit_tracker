import 'package:flutter_test/flutter_test.dart';
import 'package:habit_tracker/domain/models/habit.dart';
import 'package:habit_tracker/domain/utils/dates.dart';
import 'package:habit_tracker/domain/utils/values.dart';

void main() {
  group('parseValue', () {
    test('booleans from Excel text', () {
      expect(parseValue(HabitType.boolean, 'TRUE'), true);
      expect(parseValue(HabitType.boolean, 'FALSE'), false);
      expect(parseValue(HabitType.boolean, 'yes'), true);
      expect(parseValue(HabitType.boolean, ''), isNull);
    });

    test('time of day', () {
      expect(parseValue(HabitType.time, '7:30'), 450);
      expect(parseValue(HabitType.time, '0:00:00'), 0);
      expect(parseValue(HabitType.time, '10:15 PM'), 22 * 60 + 15);
      expect(parseValue(HabitType.time, 0.3125), 450); // Excel fraction of a day
    });

    test('durations honour the unit', () {
      expect(parseValue(HabitType.duration, '5:05:00'), 305);
      expect(parseValue(HabitType.duration, '2', unit: 'h'), 120);
      expect(parseValue(HabitType.duration, 20, unit: 'min'), 20);
      expect(parseValue(HabitType.duration, '1.5', unit: 'h'), 90);
    });

    test('numbers', () {
      expect(parseValue(HabitType.number, '6'), 6);
      expect(parseValue(HabitType.number, '7,5'), 7.5);
      expect(parseValue(HabitType.number, 'abc'), isNull);
    });
  });

  group('format', () {
    test('durations and clocks', () {
      expect(formatDuration(305), '5h 05m');
      expect(formatDuration(45), '45m');
      expect(formatDuration(120), '2h');
      expect(formatClock(450), '07:30');
      expect(formatClock(1470), '00:30');
      expect(formatDurationClock(305), '5:05');
      expect(parseClock(formatDurationClock(305)), 305);
    });
  });

  group('dates', () {
    test('logical today before day start is yesterday', () {
      expect(logicalToday(DateTime(2026, 12, 16, 1, 30), 240), DateTime.utc(2026, 12, 15));
      expect(logicalToday(DateTime(2026, 12, 16, 9), 240), DateTime.utc(2026, 12, 16));
    });

    test('week start', () {
      expect(startOfWeek(DateTime.utc(2026, 12, 16), 1), DateTime.utc(2026, 12, 14));
      expect(startOfWeek(DateTime.utc(2026, 12, 16), 7), DateTime.utc(2026, 12, 13));
    });

    test('previous range has the same length', () {
      final r = DateRange(DateTime.utc(2026, 12, 10), DateTime.utc(2026, 12, 16));
      expect(r.length, 7);
      expect(r.previous().end, DateTime.utc(2026, 12, 9));
      expect(r.previous().length, 7);
    });
  });
}
