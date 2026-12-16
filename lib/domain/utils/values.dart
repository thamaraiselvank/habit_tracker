/// Formatting and parsing of habit values.
library;

import '../models/habit.dart';

String formatNumber(double v, {int maxDecimals = 2}) {
  if (v == v.roundToDouble()) return v.toInt().toString();
  var s = v.toStringAsFixed(maxDecimals);
  while (s.contains('.') && (s.endsWith('0') || s.endsWith('.'))) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

/// 305 → "5h 05m", 45 → "45m", 120 → "2h".
String formatDuration(double minutes) {
  final negative = minutes < 0;
  final total = minutes.abs().round();
  final h = total ~/ 60;
  final m = total % 60;
  final sign = negative ? '−' : '';
  if (h == 0) return '$sign${m}m';
  if (m == 0) return '$sign${h}h';
  return '$sign${h}h ${m.toString().padLeft(2, '0')}m';
}

/// 450 → "07:30". Values ≥ 1440 (normalized past midnight) wrap around.
String formatClock(double minutes) {
  final total = minutes.round() % 1440;
  final h = total ~/ 60;
  final m = total % 60;
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

/// 305 → "5:05" (used in CSV / Excel export; parses back via [parseClock]).
String formatDurationClock(double minutes) {
  final total = minutes.round();
  return '${total ~/ 60}:${(total % 60).toString().padLeft(2, '0')}';
}

String formatValue(Habit habit, Object? value) {
  if (value == null) return '—';
  switch (habit.type) {
    case HabitType.boolean:
      return value == true ? 'Done' : 'Not done';
    case HabitType.number:
      final v = (value as num).toDouble();
      final unit = habit.unit;
      return unit == null || unit.isEmpty ? formatNumber(v) : '${formatNumber(v)} $unit';
    case HabitType.duration:
    case HabitType.computed:
      return formatDuration((value as num).toDouble());
    case HabitType.time:
      return formatClock((value as num).toDouble());
    case HabitType.text:
      return value.toString();
  }
}

/// Very short form for grid cells.
String formatValueShort(Habit habit, Object? value) {
  if (value == null) return '';
  switch (habit.type) {
    case HabitType.boolean:
      return value == true ? '✓' : '✗';
    case HabitType.number:
      return formatNumber((value as num).toDouble(), maxDecimals: 1);
    case HabitType.duration:
    case HabitType.computed:
      return formatDurationClock((value as num).toDouble());
    case HabitType.time:
      return formatClock((value as num).toDouble());
    case HabitType.text:
      return value.toString();
  }
}

/// Formats a goal target for display.
String formatTarget(Habit habit, double target) => switch (habit.type) {
  HabitType.time => formatClock(target),
  HabitType.duration || HabitType.computed => formatDuration(target),
  HabitType.number =>
    habit.unit == null || habit.unit!.isEmpty ? formatNumber(target) : '${formatNumber(target)} ${habit.unit}',
  _ => formatNumber(target),
};

String describeGoal(Habit habit) {
  if (habit.trackOnly) return 'Tracking only';
  if (habit.type == HabitType.boolean) return 'Do it';
  if (habit.type == HabitType.text) return 'Log it';
  final goal = habit.goal;
  if (goal == null) return 'Log it';
  if (goal.operator == GoalOperator.between) {
    return 'Between ${formatTarget(habit, goal.target)} and ${formatTarget(habit, goal.targetMax ?? goal.target)}';
  }
  final word = switch (goal.operator) {
    GoalOperator.atLeast => habit.type == HabitType.time ? 'By' : 'At least',
    GoalOperator.atMost => habit.type == HabitType.time ? 'By' : 'At most',
    _ => 'Exactly',
  };
  // For time habits "at most 23:30" reads better as "by 23:30";
  // "at least 07:00" as "after 07:00".
  final w = habit.type == HabitType.time && goal.operator == GoalOperator.atLeast ? 'After' : word;
  return '$w ${formatTarget(habit, goal.target)}';
}

// ---------------------------------------------------------------- parsing

bool? parseBool(Object? raw) {
  if (raw == null) return null;
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  final s = raw.toString().trim().toLowerCase();
  if (s.isEmpty) return null;
  const yes = {'true', 'yes', 'y', '1', 'done', '✓', '✔', 'x', 'ok'};
  const no = {'false', 'no', 'n', '0', 'not done', '✗', '-'};
  if (yes.contains(s)) return true;
  if (no.contains(s)) return false;
  return null;
}

/// Parses "7:30", "07:30:00", "5:05:00", "7.30 PM", "19:30" into minutes.
/// Hours are not limited to 24, so "26:10" (a duration) is accepted.
double? parseClock(String raw) {
  var s = raw.trim().toLowerCase();
  if (s.isEmpty) return null;
  var pm = false, am = false;
  if (s.endsWith('pm')) {
    pm = true;
    s = s.substring(0, s.length - 2).trim();
  } else if (s.endsWith('am')) {
    am = true;
    s = s.substring(0, s.length - 2).trim();
  }
  final parts = s.split(RegExp('[:.]'));
  if (parts.length < 2 || parts.length > 3) return null;
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final sec = parts.length == 3 ? double.tryParse(parts[2]) : 0.0;
  if (h == null || m == null || sec == null || m >= 60 || h < 0 || m < 0) return null;
  var hours = h;
  if (pm && hours < 12) hours += 12;
  if (am && hours == 12) hours = 0;
  return hours * 60 + m + sec / 60;
}

/// Converts a raw value (from a CSV / Excel cell or a text field) into the
/// stored value for a habit of [type]. Returns null when empty or unparseable.
///
/// [unit] matters for durations: plain numbers are hours when unit is 'h',
/// otherwise minutes.
Object? parseValue(HabitType type, Object? raw, {String? unit}) {
  if (raw == null) return null;
  if (raw is String && raw.trim().isEmpty) return null;
  switch (type) {
    case HabitType.boolean:
      return parseBool(raw);
    case HabitType.number:
      if (raw is num) return raw.toDouble();
      if (raw is bool) return raw ? 1.0 : 0.0;
      return double.tryParse(raw.toString().trim().replaceAll(',', '.'));
    case HabitType.duration:
      if (raw is num) return unit == 'h' ? raw * 60.0 : raw.toDouble();
      final s = raw.toString().trim();
      if (s.contains(':')) return parseClock(s);
      final n = double.tryParse(s.replaceAll(',', '.'));
      if (n == null) return null;
      return unit == 'h' ? n * 60 : n;
    case HabitType.time:
      if (raw is num) return _numberToClock(raw.toDouble());
      final s = raw.toString().trim();
      final clock = parseClock(s);
      if (clock != null) return clock % 1440;
      final n = double.tryParse(s);
      return n == null ? null : _numberToClock(n);
    case HabitType.text:
      final s = raw.toString().trim();
      return s.isEmpty ? null : s;
    case HabitType.computed:
      return null;
  }
}

double? _numberToClock(double n) {
  if (n >= 0 && n < 1) return (n * 1440).roundToDouble(); // Excel fraction of a day
  if (n >= 1 && n <= 24) return (n * 60) % 1440; // hours, e.g. 7.5
  if (n > 24 && n < 1440) return n; // already minutes
  return null;
}

/// Lower-case letters and digits only, for matching column names to habits.
String normalizeName(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

/// Formats an aggregate (average, min, max) of a numeric habit.
String formatAggregate(Habit habit, double v) => switch (habit.type) {
  HabitType.time => formatClock(v),
  HabitType.duration || HabitType.computed => formatDuration(v),
  _ =>
    habit.unit == null || habit.unit!.isEmpty
        ? formatNumber(v, maxDecimals: 1)
        : '${formatNumber(v, maxDecimals: 1)} ${habit.unit}',
};
