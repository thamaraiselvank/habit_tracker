import 'package:flutter_test/flutter_test.dart';
import 'package:habit_tracker/domain/models/entry.dart';
import 'package:habit_tracker/domain/models/habit.dart';
import 'package:habit_tracker/domain/stats/stats_engine.dart';
import 'package:habit_tracker/domain/utils/dates.dart';

final today = DateTime.utc(2026, 12, 16); // a Wednesday

Habit habit(
  String id,
  HabitType type, {
  Goal? goal,
  Schedule schedule = const Schedule.daily(),
  ComputedFormula? formula,
  bool trackOnly = false,
  DateTime? created,
}) => Habit(
  id: id,
  name: id,
  type: type,
  goal: goal,
  schedule: schedule,
  formula: formula,
  trackOnly: trackOnly,
  createdAt: created ?? today,
);

/// Builds the entries map from `{habitId: {daysAgo: value}}`.
Map<String, Map<String, Entry>> entries(Map<String, Map<int, Object?>> data) => {
  for (final h in data.entries)
    h.key: {
      for (final e in h.value.entries)
        dateKey(addDays(today, -e.key)): Entry(
          habitId: h.key,
          date: dateKey(addDays(today, -e.key)),
          value: e.value,
          updatedAt: today,
        ),
    },
};

StatsEngine engine(List<Habit> habits, Map<String, Map<int, Object?>> data) =>
    StatsEngine(habits: habits, entriesByHabit: entries(data), today: today);

void main() {
  group('status', () {
    test('boolean success, fail, missed and pending', () {
      final h = habit('ex', HabitType.boolean);
      final e = engine(
        [h],
        {
          'ex': {3: true, 2: false},
        },
      );
      expect(e.status(h, addDays(today, -3)), DayStatus.success);
      expect(e.status(h, addDays(today, -2)), DayStatus.fail);
      expect(e.status(h, addDays(today, -1)), DayStatus.missed);
      expect(e.status(h, today), DayStatus.pending);
      expect(e.status(h, addDays(today, -4)), DayStatus.notScheduled, reason: 'before tracking');
      expect(e.status(h, addDays(today, 1)), DayStatus.notScheduled, reason: 'future');
    });

    test('numeric goal at most', () {
      final h = habit('tea', HabitType.number, goal: const Goal(operator: GoalOperator.atMost, target: 2));
      final e = engine(
        [h],
        {
          'tea': {1: 2.0, 0: 3.0},
        },
      );
      expect(e.status(h, addDays(today, -1)), DayStatus.success);
      expect(e.status(h, today), DayStatus.fail);
    });

    test('bedtime after midnight fails a 23:30 goal', () {
      final h = habit(
        'sleep',
        HabitType.time,
        goal: const Goal(operator: GoalOperator.atMost, target: 23 * 60 + 30),
      );
      final e = engine(
        [h],
        {
          'sleep': {2: 23.0 * 60, 1: 30.0}, // 23:00 and 00:30
        },
      );
      expect(e.status(h, addDays(today, -2)), DayStatus.success);
      expect(e.status(h, addDays(today, -1)), DayStatus.fail);
    });

    test('weekday schedule skips other days', () {
      final h = habit(
        'work',
        HabitType.boolean,
        schedule: const Schedule.weekdays([1, 2, 3, 4, 5]),
        created: addDays(today, -10),
      );
      final e = engine([h], {});
      final saturday = DateTime.utc(2026, 12, 12);
      expect(e.status(h, saturday), DayStatus.notScheduled);
      expect(e.status(h, DateTime.utc(2026, 12, 11)), DayStatus.missed);
    });

    test('skipped entries are neutral', () {
      final h = habit('ex', HabitType.boolean);
      final e = StatsEngine(
        habits: [h],
        entriesByHabit: {
          'ex': {
            dateKey(addDays(today, -1)): Entry(
              habitId: 'ex',
              date: dateKey(addDays(today, -1)),
              skipped: true,
              updatedAt: today,
            ),
          },
        },
        today: today,
      );
      expect(e.status(h, addDays(today, -1)), DayStatus.skipped);
    });
  });

  group('computed', () {
    test('sleep hours wrap past midnight', () {
      final sleep = habit('s', HabitType.time);
      final wake = habit('w', HabitType.time);
      final hours = habit(
        'h',
        HabitType.computed,
        formula: const ComputedFormula(fromHabitId: 's', toHabitId: 'w'),
        goal: const Goal(operator: GoalOperator.atLeast, target: 420),
      );
      final e = engine(
        [sleep, wake, hours],
        {
          's': {1: 0.0, 0: 23.0 * 60},
          'w': {1: 7.5 * 60, 0: 6.0 * 60},
        },
      );
      expect(e.valueOn(hours, dateKey(addDays(today, -1))), 450);
      expect(e.valueOn(hours, dateKey(today)), 420);
      expect(e.status(hours, today), DayStatus.success);
    });
  });

  group('streaks', () {
    test('current and best streak, pending today does not break', () {
      final h = habit('ex', HabitType.boolean);
      final e = engine(
        [h],
        {
          'ex': {9: true, 8: true, 7: true, 6: true, 5: false, 4: true, 3: true, 2: true, 1: true},
        },
      );
      final s = e.streak(h);
      expect(s.current, 4);
      expect(s.best, 4);
      expect(s.lastBreak, addDays(today, -5));
      expect(s.lengthBeforeLastBreak, 4);
    });

    test('times per week counts weeks', () {
      final h = habit('gym', HabitType.boolean, schedule: const Schedule.timesPerWeek(2));
      // Weeks start Monday. Today is Wed 16 Dec.
      final e = engine(
        [h],
        {
          'gym': {
            // week of 30 Nov: 2 times
            15: true, 13: true,
            // week of 7 Dec: 2 times
            8: true, 6: true,
            // current week: 1 so far (in progress, does not break)
            1: true,
          },
        },
      );
      final s = e.streak(h);
      expect(s.inWeeks, isTrue);
      expect(s.current, 2);
    });
  });

  group('range stats', () {
    test('rate and weekday pattern', () {
      final h = habit('ex', HabitType.boolean, created: addDays(today, -13));
      final data = <int, Object?>{};
      for (var i = 1; i <= 13; i++) {
        data[i] = addDays(today, -i).weekday != DateTime.saturday;
      }
      final e = engine([h], {'ex': data});
      final r = e.rangeStats(h, DateRange(addDays(today, -13), addDays(today, -1)));
      expect(r.attempts, 13);
      expect(r.fail, 2);
      expect(r.rate, closeTo(11 / 13, 1e-9));
      expect(r.weekdayRates[DateTime.saturday], 0);
      expect(r.weekdayRates[DateTime.monday], 1);
    });

    test('numeric summary normalizes late bedtimes', () {
      final h = habit('sleep', HabitType.time, trackOnly: true);
      final e = engine(
        [h],
        {
          'sleep': {2: 23.0 * 60, 1: 60.0}, // 23:00 and 01:00 → average 00:00
        },
      );
      final r = e.rangeStats(h, DateRange(addDays(today, -2), today));
      expect(r.numeric!.average, 24 * 60);
      expect(r.rate, isNull);
    });

    test('breaking detection when the rate drops', () {
      final h = habit('ex', HabitType.boolean, created: addDays(today, -20));
      final data = <int, Object?>{};
      for (var i = 0; i <= 20; i++) {
        data[i] = i >= 10; // done in the earlier 10 days, not in the last 10
      }
      final e = engine([h], {'ex': data});
      final insight = e.insight(h, DateRange(addDays(today, -9), today));
      expect(insight.bucket, ConsistencyBucket.struggling);
      expect(insight.isBreaking, isTrue);
    });
  });

  group('correlations', () {
    test('finds a clear effect', () {
      final noPhone = habit('np', HabitType.boolean, created: addDays(today, -20));
      final sleep = habit('sl', HabitType.duration, trackOnly: true, created: addDays(today, -20));
      final np = <int, Object?>{}, sl = <int, Object?>{};
      for (var i = 1; i <= 20; i++) {
        final done = i.isEven;
        np[i] = done;
        sl[i] = done ? 480.0 + i : 400.0 + i;
      }
      final e = engine([noPhone, sleep], {'np': np, 'sl': sl});
      final c = e.correlations(DateRange(addDays(today, -20), today));
      expect(c, isNotEmpty);
      expect(c.first.cause.id, 'np');
      expect(c.first.effect.id, 'sl');
      expect(c.first.withValue, greaterThan(c.first.withoutValue));
    });
  });

  group('overall score', () {
    test('counts successes over expected', () {
      final a = habit('a', HabitType.boolean);
      final b = habit('b', HabitType.boolean);
      final e = engine(
        [a, b],
        {
          'a': {0: true},
          'b': {0: false},
        },
      );
      expect(e.dayScore(today).score, 0.5);
    });
  });

  group('period summary', () {
    test('counts perfect, good, fair and low days and the best perfect run', () {
      final a = habit('a', HabitType.boolean, created: addDays(today, -10));
      final b = habit('b', HabitType.boolean, created: addDays(today, -10));
      final e = engine(
        [a, b],
        {
          // days ago: 5 perfect, 4 perfect, 3 half, 2 perfect, 1 none done
          'a': {5: true, 4: true, 3: true, 2: true, 1: false},
          'b': {5: true, 4: true, 3: false, 2: true, 1: false},
        },
      );
      final s = e.periodSummary(DateRange(addDays(today, -5), addDays(today, -1)));
      expect(s.daysLogged, 5);
      expect(s.scoredDays, 5);
      expect(s.perfectDays, 3);
      expect(s.fairDays, 1);
      expect(s.lowDays, 1);
      expect(s.goodDays, 0);
      expect(s.bestPerfectRun, 2);
      expect(s.score, 7 / 10);
    });

    test('ignores future days', () {
      final a = habit('a', HabitType.boolean);
      final e = engine(
        [a],
        {
          'a': {0: true},
        },
      );
      final s = e.periodSummary(DateRange(today, addDays(today, 10)));
      expect(s.daysLogged, 1);
      expect(s.perfectDays, 1);
    });
  });

  group('weekly scores', () {
    test('splits the range into weeks clipped to the range', () {
      final a = habit('a', HabitType.boolean, created: addDays(today, -30));
      final e = engine(
        [a],
        {
          'a': {for (var i = 0; i <= 14; i++) i: i.isEven},
        },
      );
      // today is a Wednesday; weeks start on Monday.
      final weeks = e.weeklyScores(DateRange(addDays(today, -14), today));
      expect(weeks.first.start, addDays(today, -14));
      expect(weeks.last.end, today);
      expect(weeks.last.start.weekday, DateTime.monday);
      expect(weeks.fold<int>(0, (n, w) => n + w.total), 15);
      expect(weeks.fold<int>(0, (n, w) => n + w.success), 8);
    });
  });
}
