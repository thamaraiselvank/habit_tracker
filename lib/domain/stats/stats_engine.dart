import 'dart:math' as math;

import '../models/entry.dart';
import '../models/habit.dart';
import '../utils/dates.dart';

/// The outcome of one habit on one day.
enum DayStatus {
  /// Goal met.
  success,

  /// A value was logged but it misses the goal (or a yes/no was "no").
  fail,

  /// Nothing logged on a past scheduled day.
  missed,

  /// Today, nothing logged yet.
  pending,

  /// Deliberately skipped: ignored by streaks and rates.
  skipped,

  /// Not expected this day (other weekday, before tracking began, future).
  notScheduled,

  /// Times-per-week habit, not done this day — not a failure on its own.
  optional,

  /// The habit only records values; it is never success or failure.
  trackOnly;

  bool get countsAsAttempt => this == success || this == fail || this == missed;
}

enum ConsistencyBucket {
  consistent,
  building,
  struggling,
  noData;

  String get label => switch (this) {
    ConsistencyBucket.consistent => 'Consistent',
    ConsistencyBucket.building => 'Building',
    ConsistencyBucket.struggling => 'Struggling',
    ConsistencyBucket.noData => 'Not enough data',
  };

  static ConsistencyBucket fromRate(double? rate) {
    if (rate == null) return ConsistencyBucket.noData;
    if (rate >= 0.8) return ConsistencyBucket.consistent;
    if (rate >= 0.5) return ConsistencyBucket.building;
    return ConsistencyBucket.struggling;
  }
}

class StreakInfo {
  const StreakInfo({
    required this.current,
    required this.best,
    required this.inWeeks,
    this.lastBreak,
    this.lengthBeforeLastBreak = 0,
  });

  final int current;
  final int best;

  /// Times-per-week habits count streaks in weeks instead of days.
  final bool inWeeks;

  /// The most recent day (or week start) that ended a streak.
  final DateTime? lastBreak;

  /// How long the streak was that [lastBreak] ended.
  final int lengthBeforeLastBreak;

  String get unit => inWeeks ? (current == 1 ? 'week' : 'weeks') : (current == 1 ? 'day' : 'days');

  String unitFor(int n) => inWeeks ? (n == 1 ? 'week' : 'weeks') : (n == 1 ? 'day' : 'days');
}

class NumericSummary {
  const NumericSummary({required this.count, required this.average, required this.min, required this.max});

  final int count;
  final double average;
  final double min;
  final double max;
}

class RangeStats {
  const RangeStats({
    required this.success,
    required this.fail,
    required this.missed,
    required this.skipped,
    required this.rate,
    required this.weekdayRates,
    this.numeric,
  });

  final int success;
  final int fail;
  final int missed;
  final int skipped;

  /// Share of expected occurrences that succeeded, 0…1. Null when nothing
  /// was expected in the range.
  final double? rate;

  /// ISO weekday (1…7) → success rate on that weekday (null = no data).
  final Map<int, double?> weekdayRates;

  /// Average / min / max of logged values (numeric habits only).
  final NumericSummary? numeric;

  int get attempts => success + fail + missed;
}

class HabitInsight {
  const HabitInsight({
    required this.habit,
    required this.stats,
    required this.previousRate,
    required this.streak,
    required this.bucket,
    this.breakingReason,
  });

  final Habit habit;
  final RangeStats stats;
  final double? previousRate;
  final StreakInfo streak;
  final ConsistencyBucket bucket;

  /// Non-null when the habit is slipping: why.
  final String? breakingReason;

  bool get isBreaking => breakingReason != null;

  double? get change => stats.rate == null || previousRate == null ? null : stats.rate! - previousRate!;
}

class Correlation {
  const Correlation({
    required this.cause,
    required this.effect,
    required this.withValue,
    required this.withoutValue,
    required this.strength,
    required this.daysWith,
    required this.daysWithout,
    required this.effectIsRate,
  });

  /// The habit that was done / not done.
  final Habit cause;

  /// The habit whose value differs.
  final Habit effect;

  /// Average value (or success rate when [effectIsRate]) on days [cause] succeeded.
  final double withValue;

  /// …and on days it did not.
  final double withoutValue;

  /// Normalized effect size used for ranking (sign = direction).
  final double strength;
  final int daysWith;
  final int daysWithout;
  final bool effectIsRate;
}

class DayScore {
  const DayScore(this.day, this.success, this.total);

  final DateTime day;
  final int success;
  final int total;

  double? get score => total == 0 ? null : success / total;
}

/// Combined score over a span of days (e.g. one week).
class PeriodScore {
  const PeriodScore(this.start, this.end, this.success, this.total);

  final DateTime start;
  final DateTime end;
  final int success;
  final int total;

  double? get score => total == 0 ? null : success / total;
}

/// Day-level summary of a range (future days are left out).
class PeriodSummary {
  const PeriodSummary({
    required this.daysLogged,
    required this.scoredDays,
    required this.perfectDays,
    required this.goodDays,
    required this.fairDays,
    required this.lowDays,
    required this.bestPerfectRun,
    required this.score,
  });

  /// Days with at least one entry for an active habit.
  final int daysLogged;

  /// Days with at least one planned, scored habit.
  final int scoredDays;

  /// Score 100%.
  final int perfectDays;

  /// Score 75–99%.
  final int goodDays;

  /// Score 50–74%.
  final int fairDays;

  /// Score below 50%.
  final int lowDays;

  /// Longest run of consecutive perfect days.
  final int bestPerfectRun;

  /// Same as [StatsEngine.overallScore].
  final double? score;
}

/// Pure computation of statuses, streaks and insights.
///
/// Holds no Flutter dependencies so it can be unit tested directly.
class StatsEngine {
  StatsEngine({
    required List<Habit> habits,
    required this.entriesByHabit,
    required this.today,
    this.dayStartMinutes = 240,
    this.weekStartsOn = 1,
  }) : habits = List.unmodifiable(habits),

       _byId = {for (final h in habits) h.id: h};

  final List<Habit> habits;

  /// habitId → date → entry.
  final Map<String, Map<String, Entry>> entriesByHabit;
  final Map<String, Habit> _byId;

  /// Logical today (UTC midnight).
  final DateTime today;
  final int dayStartMinutes;
  final int weekStartsOn;

  final Map<String, DateTime?> _startCache = {};
  final Map<String, Map<String, DayStatus>> _statusCache = {};

  Habit? habitById(String id) => _byId[id];

  Entry? entry(String habitId, String date) => entriesByHabit[habitId]?[date];

  // ------------------------------------------------------------- values

  /// The value to show for a habit on a day (computed habits are calculated).
  Object? valueOn(Habit habit, String date) {
    if (habit.type == HabitType.computed) return _computed(habit, date);
    return entry(habit.id, date)?.value;
  }

  double? _computed(Habit habit, String date) {
    final f = habit.formula;
    if (f == null) return null;
    final from = entry(f.fromHabitId, date)?.value;
    final to = entry(f.toHabitId, date)?.value;
    if (from is! num || to is! num) return null;
    return ((to - from) % 1440 + 1440) % 1440;
  }

  /// Times before the day-start (e.g. 00:30 when the day starts at 04:00)
  /// belong to the end of the previous day, so they compare as 24:30.
  double normalizeTime(double minutes) => minutes < dayStartMinutes ? minutes + 1440 : minutes;

  /// Numeric value for comparisons, charts and averages.
  double? numericValue(Habit habit, String date) {
    final v = valueOn(habit, date);
    if (v is bool) return v ? 1 : 0;
    if (v is! num) return null;
    final d = v.toDouble();
    return habit.type == HabitType.time ? normalizeTime(d) : d;
  }

  /// Whether the logged value meets the goal. Null when nothing was logged.
  bool? evaluate(Habit habit, String date) {
    final v = valueOn(habit, date);
    if (v == null) return null;
    switch (habit.type) {
      case HabitType.boolean:
        return v == true;
      case HabitType.text:
        return v.toString().trim().isNotEmpty ? true : null;
      default:
        final n = numericValue(habit, date);
        if (n == null) return null;
        final goal = habit.goal;
        if (goal == null) return habit.type == HabitType.time ? true : n > 0;
        if (habit.type == HabitType.time) {
          return Goal(
            operator: goal.operator,
            target: normalizeTime(goal.target),
            targetMax: goal.targetMax == null ? null : normalizeTime(goal.targetMax!),
          ).isMet(n);
        }
        return goal.isMet(n);
    }
  }

  // ------------------------------------------------------------- status

  /// First day the habit is tracked: the earlier of its creation day and its
  /// first logged value. Null when there is nothing to track.
  DateTime? trackingStart(Habit habit) {
    if (_startCache.containsKey(habit.id)) return _startCache[habit.id];
    DateTime? start = dayOf(habit.createdAt);
    Iterable<String> keys;
    if (habit.type == HabitType.computed) {
      final from = habit.formula?.fromHabitId;
      keys = from == null ? const [] : (entriesByHabit[from]?.keys ?? const <String>[]);
      keys = keys.where((k) => _computed(habit, k) != null);
    } else {
      keys = entriesByHabit[habit.id]?.keys ?? const <String>[];
    }
    for (final k in keys) {
      final d = parseKey(k);
      if (d.isBefore(start!)) start = d;
    }
    _startCache[habit.id] = start;
    return start;
  }

  DayStatus status(Habit habit, DateTime day) {
    final key = dateKey(day);
    final cache = _statusCache.putIfAbsent(habit.id, () => {});
    return cache[key] ??= _status(habit, day, key);
  }

  DayStatus _status(Habit habit, DateTime day, String key) {
    if (day.isAfter(today)) return DayStatus.notScheduled;
    final start = trackingStart(habit);
    if (start == null || day.isBefore(start)) return DayStatus.notScheduled;
    if (habit.trackOnly) return DayStatus.trackOnly;
    if (habit.type != HabitType.computed && entry(habit.id, key)?.skipped == true) {
      return DayStatus.skipped;
    }
    if (!habit.schedule.includesWeekday(day.weekday)) return DayStatus.notScheduled;
    final ok = evaluate(habit, key);
    if (habit.schedule.kind == ScheduleKind.timesPerWeek) {
      return ok == true ? DayStatus.success : DayStatus.optional;
    }
    if (ok == null) return day == today ? DayStatus.pending : DayStatus.missed;
    return ok ? DayStatus.success : DayStatus.fail;
  }

  // ------------------------------------------------------------- streaks

  StreakInfo streak(Habit habit, {DateTime? until}) {
    final end = until == null || until.isAfter(today) ? today : dayOf(until);
    final start = trackingStart(habit);
    final weekly = habit.schedule.kind == ScheduleKind.timesPerWeek;
    if (start == null || start.isAfter(end) || habit.trackOnly) {
      return StreakInfo(current: 0, best: 0, inWeeks: weekly);
    }
    var run = 0, best = 0, before = 0;
    DateTime? lastBreak;
    if (weekly) {
      final n = habit.schedule.timesPerWeek;
      for (var w = startOfWeek(start, weekStartsOn); !w.isAfter(end); w = addDays(w, 7)) {
        var done = 0;
        for (var i = 0; i < 7; i++) {
          final d = addDays(w, i);
          if (d.isAfter(end)) break;
          if (status(habit, d) == DayStatus.success) done++;
        }
        final inProgress = !addDays(w, 6).isBefore(end);
        if (done >= n) {
          run++;
        } else if (!inProgress) {
          if (run > 0) {
            lastBreak = w;
            before = run;
          }
          run = 0;
        }
        best = math.max(best, run);
      }
    } else {
      for (var d = start; !d.isAfter(end); d = addDays(d, 1)) {
        switch (status(habit, d)) {
          case DayStatus.success:
            run++;
            best = math.max(best, run);
          case DayStatus.fail:
          case DayStatus.missed:
            if (run > 0) {
              lastBreak = d;
              before = run;
            }
            run = 0;
          default:
            break;
        }
      }
    }
    return StreakInfo(current: run, best: best, inWeeks: weekly, lastBreak: lastBreak, lengthBeforeLastBreak: before);
  }

  // ------------------------------------------------------------- ranges

  RangeStats rangeStats(Habit habit, DateRange range) {
    var success = 0, fail = 0, missed = 0, skipped = 0;
    final wdHit = <int, int>{}, wdTotal = <int, int>{};
    final values = <double>[];

    for (final d in range.days) {
      final key = dateKey(d);
      final s = status(habit, d);
      if (habit.type.isNumeric && s != DayStatus.notScheduled && s != DayStatus.skipped) {
        final v = numericValue(habit, key);
        if (v != null) values.add(v);
      }
      switch (s) {
        case DayStatus.success:
          success++;
        case DayStatus.fail:
          fail++;
        case DayStatus.missed:
          missed++;
        case DayStatus.skipped:
          skipped++;
        default:
          break;
      }
      if (s.countsAsAttempt || s == DayStatus.optional) {
        wdTotal[d.weekday] = (wdTotal[d.weekday] ?? 0) + 1;
        if (s == DayStatus.success) wdHit[d.weekday] = (wdHit[d.weekday] ?? 0) + 1;
      }
    }

    double? rate;
    if (habit.trackOnly) {
      rate = null;
    } else if (habit.schedule.kind == ScheduleKind.timesPerWeek) {
      final r = _weeklyRate(habit, range);
      rate = r.$1;
      missed = r.$2;
    } else {
      final attempts = success + fail + missed;
      rate = attempts == 0 ? null : success / attempts;
    }

    NumericSummary? numeric;
    if (values.isNotEmpty) {
      final sum = values.fold<double>(0, (a, b) => a + b);
      numeric = NumericSummary(
        count: values.length,
        average: sum / values.length,
        min: values.reduce(math.min),
        max: values.reduce(math.max),
      );
    }

    return RangeStats(
      success: success,
      fail: fail,
      missed: missed,
      skipped: skipped,
      rate: rate,
      weekdayRates: {
        for (var wd = 1; wd <= 7; wd++) wd: (wdTotal[wd] ?? 0) == 0 ? null : (wdHit[wd] ?? 0) / wdTotal[wd]!,
      },
      numeric: numeric,
    );
  }

  /// (rate, missed occurrences) for a times-per-week habit.
  /// Partial weeks at the edges expect a proportional number of
  /// occurrences; the current week only counts once its target is met.
  (double?, int) _weeklyRate(Habit habit, DateRange range) {
    final n = habit.schedule.timesPerWeek;
    final start = trackingStart(habit);
    if (start == null || n <= 0) return (null, 0);
    var achieved = 0, expected = 0, missed = 0;
    for (var w = startOfWeek(range.start, weekStartsOn); !w.isAfter(range.end); w = addDays(w, 7)) {
      var eligible = 0, done = 0;
      for (var i = 0; i < 7; i++) {
        final d = addDays(w, i);
        if (!range.contains(d) || d.isBefore(start) || d.isAfter(today)) continue;
        final s = status(habit, d);
        if (s == DayStatus.skipped) continue;
        eligible++;
        if (s == DayStatus.success) done++;
      }
      if (eligible == 0) continue;
      final weekTarget = (n * eligible / 7).ceil().clamp(1, n);
      final inProgress = !addDays(w, 6).isBefore(today);
      if (inProgress && done < weekTarget) continue;
      achieved += math.min(done, weekTarget);
      expected += weekTarget;
      missed += math.max(0, weekTarget - done);
    }
    return (expected == 0 ? null : achieved / expected, missed);
  }

  HabitInsight insight(Habit habit, DateRange range) {
    final stats = rangeStats(habit, range);
    final previous = rangeStats(habit, range.previous()).rate;
    final streakInfo = streak(habit, until: range.end);
    String? reason;
    if (!habit.trackOnly) {
      final rate = stats.rate;
      final lastBreak = streakInfo.lastBreak;
      if (rate != null && previous != null && previous >= 0.5 && previous - rate >= 0.2) {
        reason = 'Dropped from ${(previous * 100).round()}% to ${(rate * 100).round()}%';
      } else if (lastBreak != null &&
          streakInfo.current == 0 &&
          streakInfo.lengthBeforeLastBreak >= 4 &&
          range.contains(lastBreak) &&
          daysBetween(lastBreak, range.end) <= 7) {
        reason = 'A ${streakInfo.lengthBeforeLastBreak}-${streakInfo.unitFor(1)} streak broke recently';
      }
    }
    return HabitInsight(
      habit: habit,
      stats: stats,
      previousRate: previous,
      streak: streakInfo,
      bucket: habit.trackOnly ? ConsistencyBucket.noData : ConsistencyBucket.fromRate(stats.rate),
      breakingReason: reason,
    );
  }

  /// Scored, non-archived habits.
  Iterable<Habit> get scoredHabits => habits.where((h) => !h.archived && h.isScored);

  /// Share of expected habits done on [day] (times-per-week habits only add
  /// to it when done).
  DayScore dayScore(DateTime day) {
    var s = 0, t = 0;
    for (final h in scoredHabits) {
      final st = status(h, day);
      if (st == DayStatus.success) {
        s++;
        t++;
      } else if (st == DayStatus.fail || st == DayStatus.missed) {
        t++;
      }
    }
    return DayScore(dayOf(day), s, t);
  }

  List<DayScore> dayScores(DateRange range) => [for (final d in range.days) dayScore(d)];

  /// Combined score for a range: all successes ÷ all expected occurrences.
  double? overallScore(DateRange range) {
    var s = 0, t = 0;
    for (final d in range.days) {
      final ds = dayScore(d);
      s += ds.success;
      t += ds.total;
    }
    return t == 0 ? null : s / t;
  }

  /// Success rate by weekday across all scored habits.
  Map<int, double?> overallWeekdayRates(DateRange range) {
    final hit = <int, int>{}, total = <int, int>{};
    for (final d in range.days) {
      final ds = dayScore(d);
      hit[d.weekday] = (hit[d.weekday] ?? 0) + ds.success;
      total[d.weekday] = (total[d.weekday] ?? 0) + ds.total;
    }
    return {for (var wd = 1; wd <= 7; wd++) wd: (total[wd] ?? 0) == 0 ? null : (hit[wd] ?? 0) / total[wd]!};
  }

  /// Combined score per week (weeks start on [weekStartsOn]); the first and
  /// last week are clipped to [range].
  List<PeriodScore> weeklyScores(DateRange range) {
    final result = <PeriodScore>[];
    var w = startOfWeek(range.start, weekStartsOn);
    while (!w.isAfter(range.end)) {
      final from = w.isBefore(range.start) ? range.start : w;
      final last = addDays(w, 6);
      final to = last.isAfter(range.end) ? range.end : last;
      var s = 0, t = 0;
      for (final d in DateRange(from, to).days) {
        final ds = dayScore(d);
        s += ds.success;
        t += ds.total;
      }
      result.add(PeriodScore(from, to, s, t));
      w = addDays(w, 7);
    }
    return result;
  }

  /// Day-level summary of a range: how many days were logged, perfect,
  /// good, and so on.
  PeriodSummary periodSummary(DateRange range) {
    final end = range.end.isAfter(today) ? today : range.end;
    final active = habits.where((h) => !h.archived).toList();
    var logged = 0, scored = 0, perfect = 0, good = 0, fair = 0, low = 0, run = 0, bestRun = 0;
    var s = 0, t = 0;
    if (!end.isBefore(range.start)) {
      for (final d in DateRange(range.start, end).days) {
        final key = dateKey(d);
        if (active.any((h) => entry(h.id, key) != null)) logged++;
        final ds = dayScore(d);
        s += ds.success;
        t += ds.total;
        final score = ds.score;
        if (score == null) continue;
        scored++;
        if (score >= 1) {
          perfect++;
          run++;
          if (run > bestRun) bestRun = run;
        } else {
          run = 0;
          if (score >= 0.75) {
            good++;
          } else if (score >= 0.5) {
            fair++;
          } else {
            low++;
          }
        }
      }
    }
    return PeriodSummary(
      daysLogged: logged,
      scoredDays: scored,
      perfectDays: perfect,
      goodDays: good,
      fairDays: fair,
      lowDays: low,
      bestPerfectRun: bestRun,
      score: t == 0 ? null : s / t,
    );
  }

  // ------------------------------------------------------------- correlations

  /// Finds habits whose values differ clearly between days another habit was
  /// done and days it was not. Needs at least [minDays] days on each side.
  List<Correlation> correlations(DateRange range, {int minDays = 3, int limit = 6}) {
    final active = habits.where((h) => !h.archived).toList();
    final causes = active.where((h) => h.type == HabitType.boolean || (h.isScored && h.type != HabitType.text));
    final results = <Correlation>[];

    for (final a in causes) {
      final yes = <String>[], no = <String>[];
      for (final d in range.days) {
        if (d.isAfter(today)) break;
        final key = dateKey(d);
        final ok = evaluate(a, key);
        if (ok == true) {
          yes.add(key);
        } else if (ok == false || (a.type == HabitType.boolean && status(a, d) == DayStatus.missed)) {
          no.add(key);
        }
      }
      if (yes.length < minDays || no.length < minDays) continue;

      for (final b in active) {
        if (b.id == a.id) continue;
        if (b.type == HabitType.computed && (b.formula?.fromHabitId == a.id || b.formula?.toHabitId == a.id)) {
          continue;
        }
        if (b.type.isNumeric) {
          final vy = [for (final k in yes) numericValue(b, k)].whereType<double>().toList();
          final vn = [for (final k in no) numericValue(b, k)].whereType<double>().toList();
          if (vy.length < minDays || vn.length < minDays) continue;
          final all = [...vy, ...vn];
          final mean = all.reduce((x, y) => x + y) / all.length;
          final variance = all.map((v) => (v - mean) * (v - mean)).reduce((x, y) => x + y) / all.length;
          final sd = math.sqrt(variance);
          if (sd < 1e-9) continue;
          final my = vy.reduce((x, y) => x + y) / vy.length;
          final mn = vn.reduce((x, y) => x + y) / vn.length;
          final strength = (my - mn) / sd;
          if (strength.abs() < 0.5) continue;
          results.add(
            Correlation(
              cause: a,
              effect: b,
              withValue: my,
              withoutValue: mn,
              strength: strength,
              daysWith: vy.length,
              daysWithout: vn.length,
              effectIsRate: false,
            ),
          );
        } else if (b.type == HabitType.boolean && b.isScored) {
          double? rateOf(List<String> keys) {
            var hit = 0, total = 0;
            for (final k in keys) {
              final s = status(b, parseKey(k));
              if (s.countsAsAttempt) {
                total++;
                if (s == DayStatus.success) hit++;
              }
            }
            return total < minDays ? null : hit / total;
          }

          final ry = rateOf(yes), rn = rateOf(no);
          if (ry == null || rn == null) continue;
          final diff = ry - rn;
          if (diff.abs() < 0.25) continue;
          results.add(
            Correlation(
              cause: a,
              effect: b,
              withValue: ry,
              withoutValue: rn,
              strength: diff * 2,
              daysWith: yes.length,
              daysWithout: no.length,
              effectIsRate: true,
            ),
          );
        }
      }
    }
    results.sort((x, y) => y.strength.abs().compareTo(x.strength.abs()));
    return results.take(limit).toList();
  }
}
