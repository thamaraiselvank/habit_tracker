import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../domain/models/habit.dart';
import '../../domain/stats/stats_engine.dart';
import '../../domain/utils/dates.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import '../entries/entry_sheet.dart';

/// Line chart of a value per day (gaps where nothing was logged).
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.points,
    required this.format,
    this.color,
    this.goalLines = const [],
    this.minY,
    this.maxY,
    this.height = 200,
    this.showDots = true,
  });

  /// (day, value) pairs in date order; null values leave a gap.
  final List<(DateTime, double?)> points;
  final String Function(double) format;
  final Color? color;
  final List<double> goalLines;
  final double? minY;
  final double? maxY;
  final double height;
  final bool showDots;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = color ?? theme.colorScheme.primary;
    final values = points.map((p) => p.$2).whereType<double>().toList();
    if (values.isEmpty) {
      return SizedBox(
        height: height / 2,
        child: Center(child: Text('No values in this period', style: theme.textTheme.bodySmall)),
      );
    }
    final allY = [...values, ...goalLines];
    var lo = minY ?? allY.reduce(math.min);
    var hi = maxY ?? allY.reduce(math.max);
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    final pad = (hi - lo) * 0.1;
    if (minY == null) lo -= pad;
    if (maxY == null) hi += pad;

    // Split into segments at gaps so missing days are not bridged.
    final segments = <List<FlSpot>>[];
    var current = <FlSpot>[];
    for (var i = 0; i < points.length; i++) {
      final v = points[i].$2;
      if (v == null) {
        if (current.isNotEmpty) segments.add(current);
        current = [];
      } else {
        current.add(FlSpot(i.toDouble(), v));
      }
    }
    if (current.isNotEmpty) segments.add(current);

    final n = points.length;
    final labelEvery = math.max(1, (n / 5).ceil());
    final dense = n > 45;

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: math.max(1, n - 1).toDouble(),
          minY: lo,
          maxY: hi,
          lineBarsData: [
            for (final s in segments)
              LineChartBarData(
                spots: s,
                isCurved: true,
                preventCurveOverShooting: true,
                color: c,
                barWidth: 2.5,
                dotData: FlDotData(show: showDots && !dense),
                belowBarData: BarAreaData(show: true, color: c.withValues(alpha: 0.08)),
              ),
          ],
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              for (final g in goalLines)
                HorizontalLine(
                  y: g,
                  color: StatusColors.success.withValues(alpha: 0.8),
                  strokeWidth: 1.5,
                  dashArray: [6, 4],
                ),
            ],
          ),
          gridData: FlGridData(
            drawVerticalLine: false,
            getDrawingHorizontalLine: (_) =>
                FlLine(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4), strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 48,
                getTitlesWidget: (v, meta) {
                  if (v == meta.min || v == meta.max) return const SizedBox.shrink();
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(format(v), style: theme.textTheme.labelSmall),
                  );
                },
              ),
            ),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                interval: 1,
                reservedSize: 24,
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (i < 0 || i >= n || i % labelEvery != 0 || (v - i).abs() > 1e-6) {
                    return const SizedBox.shrink();
                  }
                  return SideTitleWidget(
                    meta: meta,
                    child: Text(DateFormat('d MMM').format(points[i].$1), style: theme.textTheme.labelSmall),
                  );
                },
              ),
            ),
          ),
          lineTouchData: LineTouchData(
            touchTooltipData: LineTouchTooltipData(
              getTooltipColor: (_) => theme.colorScheme.inverseSurface,
              getTooltipItems: (spots) => [
                for (final s in spots)
                  LineTooltipItem(
                    '${DateFormat('EEE d MMM').format(points[s.x.round()].$1)}\n${format(s.y)}',
                    TextStyle(color: theme.colorScheme.onInverseSurface, fontSize: 12),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Success rate per weekday, ordered from the configured week start.
class WeekdayChart extends StatelessWidget {
  const WeekdayChart({super.key, required this.rates, required this.weekStartsOn, this.height = 160});

  final Map<int, double?> rates;
  final int weekStartsOn;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final order = [for (var i = 0; i < 7; i++) (weekStartsOn - 1 + i) % 7 + 1];
    return SizedBox(
      height: height,
      child: BarChart(
        BarChartData(
          maxY: 1,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          barGroups: [
            for (var i = 0; i < 7; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: rates[order[i]] ?? 0,
                    width: 18,
                    color: rates[order[i]] == null ? StatusColors.neutral : StatusColors.forRate(rates[order[i]]),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
                    backDrawRodData: BackgroundBarChartRodData(
                      show: true,
                      toY: 1,
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
          ],
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: const AxisTitles(),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 46,
                getTitlesWidget: (v, meta) {
                  final wd = order[v.round()];
                  return SideTitleWidget(
                    meta: meta,
                    space: 4,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(weekdayShort[wd - 1], style: theme.textTheme.labelSmall),
                        Text(
                          percent(rates[wd]),
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          barTouchData: const BarTouchData(enabled: false),
        ),
      ),
    );
  }
}

/// Calendar heat map for one habit: one column per week, one row per weekday.
class HabitHeatmap extends ConsumerWidget {
  const HabitHeatmap({super.key, required this.habit, required this.range});

  final Habit habit;
  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(statsEngineProvider);
    final theme = Theme.of(context);
    final weekStart = engine.weekStartsOn;
    final first = startOfWeek(range.start, weekStart);
    final weeks = (daysBetween(first, range.end) ~/ 7) + 1;
    const cell = 18.0, gap = 3.0;

    Color colorFor(DateTime d) {
      if (!range.contains(d) || d.isAfter(engine.today)) return Colors.transparent;
      final s = engine.status(habit, d);
      if (s == DayStatus.trackOnly) {
        return engine.valueOn(habit, dateKey(d)) == null
            ? theme.colorScheme.surfaceContainerHighest
            : StatusColors.forStatus(s, theme.colorScheme);
      }
      if (s == DayStatus.notScheduled || s == DayStatus.optional) {
        return theme.colorScheme.surfaceContainerHighest;
      }
      return StatusColors.forStatus(s, theme.colorScheme);
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      reverse: true,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              const SizedBox(height: 16),
              for (var i = 0; i < 7; i++)
                SizedBox(
                  height: cell + gap,
                  width: 16,
                  child: Text(weekdayLetter[(weekStart - 1 + i) % 7], style: theme.textTheme.labelSmall),
                ),
            ],
          ),
          for (var w = 0; w < weeks; w++)
            Column(
              children: [
                SizedBox(
                  height: 16,
                  width: cell + gap,
                  child: Builder(
                    builder: (_) {
                      final d = addDays(first, w * 7);
                      final showMonth = w == 0 || d.day <= 7;
                      return showMonth
                          ? OverflowBox(
                              maxWidth: 40,
                              alignment: Alignment.centerLeft,
                              child: Text(DateFormat('MMM').format(d), style: theme.textTheme.labelSmall),
                            )
                          : const SizedBox.shrink();
                    },
                  ),
                ),
                for (var i = 0; i < 7; i++)
                  Builder(
                    builder: (context) {
                      final d = addDays(first, w * 7 + i);
                      final inRange = range.contains(d) && !d.isAfter(engine.today);
                      return Padding(
                        padding: const EdgeInsets.only(right: gap, bottom: gap),
                        child: Tooltip(
                          message: DateFormat('EEE d MMM').format(d),
                          child: InkWell(
                            onTap: inRange ? () => showEntrySheet(context, habit, dateKey(d)) : null,
                            borderRadius: BorderRadius.circular(4),
                            child: Container(
                              width: cell,
                              height: cell,
                              decoration: BoxDecoration(
                                color: colorFor(d),
                                borderRadius: BorderRadius.circular(4),
                                border: d == engine.today ? Border.all(color: theme.colorScheme.onSurface) : null,
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Stacked bar: share of perfect / good / fair / low days.
class DayQualityBar extends StatelessWidget {
  const DayQualityBar({super.key, required this.summary, this.showLegend = true});

  final PeriodSummary summary;
  final bool showLegend;

  static const _colors = [StatusColors.success, Color(0xFF8BC34A), StatusColors.warning, StatusColors.fail];
  static const _labels = ['Perfect', '75%+', '50–74%', 'Below 50%'];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final counts = [summary.perfectDays, summary.goodDays, summary.fairDays, summary.lowDays];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 12,
            child: Row(
              children: [
                for (var i = 0; i < 4; i++)
                  if (counts[i] > 0)
                    Expanded(
                      flex: counts[i],
                      child: Container(color: _colors[i]),
                    ),
              ],
            ),
          ),
        ),
        if (showLegend) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              for (var i = 0; i < 4; i++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(color: _colors[i], shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 4),
                    Text('${_labels[i]} · ${counts[i]}', style: theme.textTheme.labelSmall),
                  ],
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Combined score per week as bars, with the week's start date underneath.
class WeeklyScoreChart extends StatelessWidget {
  const WeeklyScoreChart({super.key, required this.weeks, this.height = 170});

  final List<PeriodScore> weeks;
  final double height;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = weeks.length;
    final labelEvery = math.max(1, (n / 6).ceil());
    final barWidth = n <= 6 ? 26.0 : (n <= 10 ? 18.0 : (n <= 16 ? 12.0 : 7.0));
    return SizedBox(
      height: height,
      child: BarChart(
        BarChartData(
          maxY: 1,
          minY: 0,
          alignment: BarChartAlignment.spaceAround,
          barGroups: [
            for (var i = 0; i < n; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: weeks[i].score ?? 0,
                    width: barWidth,
                    color: StatusColors.forRate(weeks[i].score),
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                    backDrawRodData: BackgroundBarChartRodData(
                      show: true,
                      toY: 1,
                      color: theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
          ],
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            leftTitles: const AxisTitles(),
            bottomTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                getTitlesWidget: (v, meta) {
                  final i = v.round();
                  if (i % labelEvery != 0) return const SizedBox.shrink();
                  return SideTitleWidget(
                    meta: meta,
                    space: 4,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(DateFormat('d MMM').format(weeks[i].start), style: theme.textTheme.labelSmall),
                        Text(
                          percent(weeks[i].score),
                          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
          barTouchData: BarTouchData(
            touchTooltipData: BarTouchTooltipData(
              getTooltipColor: (_) => theme.colorScheme.inverseSurface,
              getTooltipItem: (group, _, rod, _) {
                final w = weeks[group.x];
                return BarTooltipItem(
                  '${DateFormat('d MMM').format(w.start)} – ${DateFormat('d MMM').format(w.end)}\n'
                  '${percent(w.score)} · ${w.success}/${w.total}',
                  TextStyle(color: theme.colorScheme.onInverseSurface, fontSize: 12),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Calendar heat map of the overall day score: one column per week.
class ScoreHeatmap extends ConsumerWidget {
  const ScoreHeatmap({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(statsEngineProvider);
    final theme = Theme.of(context);
    final weekStart = engine.weekStartsOn;
    final first = startOfWeek(range.start, weekStart);
    final weeks = (daysBetween(first, range.end) ~/ 7) + 1;
    const gap = 3.0;

    Color colorFor(DateTime d) {
      if (!range.contains(d) || d.isAfter(engine.today)) return Colors.transparent;
      final score = engine.dayScore(d).score;
      if (score == null) return theme.colorScheme.surfaceContainerHighest;
      // Light to strong green with the score; low days lean red.
      if (score < 0.5) return Color.lerp(StatusColors.fail, StatusColors.warning, score * 2)!.withValues(alpha: 0.7);
      return StatusColors.success.withValues(alpha: 0.3 + 0.7 * (score - 0.5) * 2);
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Fit up to ~16 weeks without scrolling; longer ranges scroll, newest first.
        final cell = ((constraints.maxWidth - 20) / math.min(weeks, 16) - gap).clamp(10.0, 26.0);
        final grid = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Column(
              children: [
                for (var i = 0; i < 7; i++)
                  SizedBox(
                    height: cell + gap,
                    width: 18,
                    child: Text(weekdayLetter[(weekStart - 1 + i) % 7], style: theme.textTheme.labelSmall),
                  ),
              ],
            ),
            for (var w = 0; w < weeks; w++)
              Column(
                children: [
                  for (var i = 0; i < 7; i++)
                    Builder(
                      builder: (_) {
                        final d = addDays(first, w * 7 + i);
                        final score = range.contains(d) && !d.isAfter(engine.today) ? engine.dayScore(d) : null;
                        return Padding(
                          padding: const EdgeInsets.only(right: gap, bottom: gap),
                          child: Tooltip(
                            message: score == null
                                ? DateFormat('EEE d MMM').format(d)
                                : '${DateFormat('EEE d MMM').format(d)} · ${percent(score.score)}',
                            child: Container(
                              width: cell,
                              height: cell,
                              decoration: BoxDecoration(
                                color: colorFor(d),
                                borderRadius: BorderRadius.circular(4),
                                border: d == engine.today ? Border.all(color: theme.colorScheme.onSurface) : null,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
          ],
        );
        return weeks > 16 ? SingleChildScrollView(scrollDirection: Axis.horizontal, reverse: true, child: grid) : grid;
      },
    );
  }
}

/// Tiny line chart without axes, for list rows.
class Sparkline extends StatelessWidget {
  const Sparkline({super.key, required this.values, this.color, this.height = 36, this.goal});

  final List<double?> values;
  final Color? color;
  final double height;
  final double? goal;

  @override
  Widget build(BuildContext context) {
    final c = color ?? Theme.of(context).colorScheme.primary;
    final spots = [
      for (var i = 0; i < values.length; i++)
        if (values[i] != null) FlSpot(i.toDouble(), values[i]!),
    ];
    if (spots.length < 2) return SizedBox(height: height);
    final ys = [...spots.map((s) => s.y), ?goal];
    var lo = ys.reduce(math.min), hi = ys.reduce(math.max);
    if (hi - lo < 1e-9) {
      lo -= 1;
      hi += 1;
    }
    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: math.max(1, values.length - 1).toDouble(),
          minY: lo,
          maxY: hi,
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: true,
              preventCurveOverShooting: true,
              color: c,
              barWidth: 2,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: true, color: c.withValues(alpha: 0.1)),
            ),
          ],
          extraLinesData: ExtraLinesData(
            horizontalLines: [
              if (goal != null)
                HorizontalLine(y: goal!, color: StatusColors.success.withValues(alpha: 0.7), dashArray: [4, 3]),
            ],
          ),
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: const FlTitlesData(show: false),
          lineTouchData: const LineTouchData(enabled: false),
        ),
      ),
    );
  }
}
