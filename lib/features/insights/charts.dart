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
