import '../domain/models/habit.dart';
import '../domain/stats/stats_engine.dart';
import '../domain/utils/dates.dart';
import '../domain/utils/values.dart';

/// Builds the "wide" table — one row per day, one column per habit — in the
/// same shape as the original Excel sheet. Values are written so that they
/// parse back through [parseValue] (round-trip safe).
List<List<Object?>> buildWideTable(StatsEngine engine, List<Habit> habits, DateRange range) {
  final rows = <List<Object?>>[
    ['Date', ...habits.map((h) => h.name)],
  ];
  for (final day in range.days) {
    final key = dateKey(day);
    final values = [for (final h in habits) exportCell(h, engine.valueOn(h, key))];
    if (values.every((v) => v == null)) continue;
    rows.add([key, ...values]);
  }
  return rows;
}

Object? exportCell(Habit habit, Object? value) {
  if (value == null) return null;
  return switch (habit.type) {
    HabitType.boolean => value == true ? 'TRUE' : 'FALSE',
    HabitType.number => _plainNumber((value as num).toDouble()),
    HabitType.duration || HabitType.computed => formatDurationClock((value as num).toDouble()),
    HabitType.time => formatClock((value as num).toDouble()),
    HabitType.text => value.toString(),
  };
}

num _plainNumber(double n) => n == n.roundToDouble() ? n.toInt() : n;

/// Range of days that have any logged data, or null when there is none.
DateRange? dataRange(StatsEngine engine, DateTime today) {
  DateTime? first;
  for (final m in engine.entriesByHabit.values) {
    for (final k in m.keys) {
      final d = parseKey(k);
      if (first == null || d.isBefore(first)) first = d;
    }
  }
  if (first == null) return null;
  return DateRange(first, first.isAfter(today) ? first : today);
}

/// One row per habit with its consistency for [range] — the Excel summary sheet.
List<List<Object?>> buildSummaryTable(StatsEngine engine, List<Habit> habits, DateRange range) {
  final rows = <List<Object?>>[
    [
      'Habit',
      'Type',
      'Goal',
      'Schedule',
      'Status',
      'Consistency %',
      'Previous period %',
      'Done',
      'Not met',
      'Missed',
      'Skipped',
      'Current streak',
      'Best streak',
      'Average',
      'Min',
      'Max',
      'Note',
    ],
  ];
  for (final h in habits) {
    final i = engine.insight(h, range);
    final n = i.stats.numeric;
    String? fmt(double? v) => v == null
        ? null
        : switch (h.type) {
            HabitType.time => formatClock(v),
            HabitType.duration || HabitType.computed => formatDuration(v),
            _ => formatNumber(v),
          };
    rows.add([
      h.name,
      h.type.label,
      describeGoal(h),
      h.schedule.describe(),
      h.trackOnly ? 'Tracking only' : i.bucket.label,
      i.stats.rate == null ? null : (i.stats.rate! * 100).round(),
      i.previousRate == null ? null : (i.previousRate! * 100).round(),
      i.stats.success,
      i.stats.fail,
      i.stats.missed,
      i.stats.skipped,
      h.trackOnly ? null : '${i.streak.current} ${i.streak.unitFor(i.streak.current)}',
      h.trackOnly ? null : '${i.streak.best} ${i.streak.unitFor(i.streak.best)}',
      fmt(n?.average),
      fmt(n?.min),
      fmt(n?.max),
      i.breakingReason,
    ]);
  }
  return rows;
}
