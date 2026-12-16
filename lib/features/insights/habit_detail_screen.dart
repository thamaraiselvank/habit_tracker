import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../domain/models/habit.dart';
import '../../domain/stats/stats_engine.dart';
import '../../domain/utils/dates.dart';
import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import '../habits/habit_form_screen.dart';
import 'charts.dart';
import 'range_picker.dart';

class HabitDetailScreen extends ConsumerWidget {
  const HabitDetailScreen({super.key, required this.habitId});

  final String habitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habit = ref.watch(appDataProvider.select((d) => d.habit(habitId)));
    if (habit == null) {
      return const Scaffold(body: Center(child: Text('This habit was deleted.')));
    }
    final engine = ref.watch(statsEngineProvider);
    final range = ref.watch(insightsRangeProvider).range;
    final theme = Theme.of(context);
    final insight = engine.insight(habit, range);
    final stats = insight.stats;
    final streak = insight.streak;
    final overallStreak = engine.streak(habit);
    final start = engine.trackingStart(habit);
    final allTime = start == null || start.isAfter(engine.today)
        ? null
        : engine.rangeStats(habit, DateRange(start, engine.today)).rate;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            HabitAvatar(habit, size: 32),
            const SizedBox(width: 10),
            Expanded(child: Text(habit.name, overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitFormScreen(habit: habit))),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              '${habit.type.label} · ${describeGoal(habit)} · ${habit.schedule.describe()}',
              style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
          const RangePickerBar(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (insight.breakingReason != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: StatusColors.fail.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.warning_amber_rounded, color: StatusColors.fail),
                        const SizedBox(width: 10),
                        Expanded(child: Text(insight.breakingReason!)),
                      ],
                    ),
                  ),
                if (!habit.trackOnly)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatPill(
                        label: insight.bucket.label,
                        value: percent(stats.rate),
                        color: StatusColors.forRate(stats.rate),
                      ),
                      StatPill(
                        label: 'Previous period',
                        value: percent(insight.previousRate),
                        color: StatusColors.forRate(insight.previousRate),
                      ),
                      StatPill(
                        label: 'Current streak',
                        value: '${overallStreak.current} ${overallStreak.unit}',
                        icon: Icons.local_fire_department,
                        color: StatusColors.warning,
                      ),
                      StatPill(
                        label: 'Best streak',
                        value: '${overallStreak.best} ${overallStreak.unitFor(overallStreak.best)}',
                        icon: Icons.emoji_events_outlined,
                        color: StatusColors.building,
                      ),
                      StatPill(label: 'All time', value: percent(allTime), color: StatusColors.forRate(allTime)),
                    ],
                  ),
                if (!habit.trackOnly) ...[const SizedBox(height: 12), _Breakdown(stats: stats)],
                if (streak.lastBreak != null && !habit.trackOnly)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'Last break: ${DateFormat('EEE d MMM').format(streak.lastBreak!)}, '
                      'ending a ${streak.lengthBeforeLastBreak}-${streak.unitFor(1)} streak.',
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                if (stats.numeric != null) ...[
                  const SectionHeader('Values'),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      StatPill(label: 'Average', value: formatAggregate(habit, stats.numeric!.average)),
                      StatPill(label: 'Lowest', value: formatAggregate(habit, stats.numeric!.min)),
                      StatPill(label: 'Highest', value: formatAggregate(habit, stats.numeric!.max)),
                      StatPill(label: 'Days logged', value: '${stats.numeric!.count}'),
                    ],
                  ),
                ],
                SectionHeader(habit.type.isNumeric ? 'Trend' : '7-day success rate'),
                Card(
                  child: Padding(padding: const EdgeInsets.fromLTRB(4, 16, 16, 8), child: _trend(habit, engine, range)),
                ),
                const SectionHeader('Calendar'),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: HabitHeatmap(habit: habit, range: range),
                  ),
                ),
                if (!habit.trackOnly && stats.weekdayRates.values.any((v) => v != null)) ...[
                  const SectionHeader('By day of week'),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                      child: WeekdayChart(rates: stats.weekdayRates, weekStartsOn: engine.weekStartsOn),
                    ),
                  ),
                  _weekdayHint(context, stats.weekdayRates),
                ],
                ..._notes(engine, habit, range),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _trend(Habit habit, StatsEngine engine, DateRange range) {
    final color = Color(habit.color ?? 0xFF3F7D6E);
    if (habit.type.isNumeric) {
      final goal = habit.goal;
      double norm(double v) => habit.type == HabitType.time ? engine.normalizeTime(v) : v;
      return TrendChart(
        points: [for (final d in range.days) (d, engine.numericValue(habit, dateKey(d)))],
        format: (v) => formatAggregate(habit, v),
        color: color,
        goalLines: [
          if (goal != null && !habit.trackOnly) norm(goal.target),
          if (goal != null && goal.operator == GoalOperator.between && goal.targetMax != null && !habit.trackOnly)
            norm(goal.targetMax!),
        ],
      );
    }
    final points = <(DateTime, double?)>[];
    for (final d in range.days) {
      final r = engine.rangeStats(habit, DateRange(addDays(d, -6), d)).rate;
      points.add((d, r == null ? null : r * 100));
    }
    return TrendChart(
      points: points,
      format: (v) => '${v.round()}%',
      minY: 0,
      maxY: 100,
      showDots: false,
      color: color,
    );
  }

  Widget _weekdayHint(BuildContext context, Map<int, double?> rates) {
    final known = rates.entries.where((e) => e.value != null).toList()..sort((a, b) => a.value!.compareTo(b.value!));
    if (known.length < 3 || known.last.value! - known.first.value! < 0.2) return const SizedBox.shrink();
    const names = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        'You miss this most on ${names[known.first.key - 1]} (${percent(known.first.value)}) '
        'and do best on ${names[known.last.key - 1]} (${percent(known.last.value)}).',
        style: Theme.of(context).textTheme.bodyMedium,
      ),
    );
  }

  List<Widget> _notes(StatsEngine engine, Habit habit, DateRange range) {
    final notes = <(DateTime, String)>[];
    for (final d in range.days.toList().reversed) {
      final n = engine.entry(habit.id, dateKey(d))?.note;
      if (n != null && n.isNotEmpty) notes.add((d, n));
    }
    if (notes.isEmpty) return const [];
    return [
      const SectionHeader('Notes'),
      Card(
        child: Column(
          children: [
            for (final (d, n) in notes.take(20))
              ListTile(dense: true, title: Text(n), subtitle: Text(DateFormat('EEE d MMM yyyy').format(d))),
          ],
        ),
      ),
    ];
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({required this.stats});

  final RangeStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = stats.success + stats.fail + stats.missed;
    if (total == 0) return const SizedBox.shrink();
    final missedColor = StatusColors.fail.withValues(alpha: 0.45);
    Widget seg(int n, Color c) => n == 0
        ? const SizedBox.shrink()
        : Expanded(
            flex: n,
            child: Container(color: c),
          );
    Widget legend(String label, int n, Color c) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text('$label $n', style: theme.textTheme.labelSmall),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: SizedBox(
            height: 10,
            child: Row(
              children: [
                seg(stats.success, StatusColors.success),
                seg(stats.fail, StatusColors.fail),
                seg(stats.missed, missedColor),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          children: [
            legend('Done', stats.success, StatusColors.success),
            legend('Not met', stats.fail, StatusColors.fail),
            legend('Not logged', stats.missed, missedColor),
            if (stats.skipped > 0) legend('Skipped', stats.skipped, StatusColors.neutral),
          ],
        ),
      ],
    );
  }
}
