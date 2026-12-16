import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../domain/stats/stats_engine.dart';
import '../../domain/utils/dates.dart';
import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import '../entries/entry_sheet.dart';
import '../habits/habit_form_screen.dart';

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
    final today = ref.watch(todayProvider);
    final theme = Theme.of(context);
    final streak = engine.streak(habit);
    final last7 = engine.rangeStats(habit, DateRange.lastDays(today, 7));
    final last30 = engine.rangeStats(habit, DateRange.lastDays(today, 30));
    final start = engine.trackingStart(habit);
    final all = start == null || start.isAfter(today) ? null : engine.rangeStats(habit, DateRange(start, today));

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
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Text(
            '${habit.type.label} · ${describeGoal(habit)} · ${habit.schedule.describe()}',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          if (!habit.trackOnly)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatPill(
                  label: 'Current streak',
                  value: '${streak.current} ${streak.unit}',
                  icon: Icons.local_fire_department,
                  color: StatusColors.warning,
                ),
                StatPill(
                  label: 'Best streak',
                  value: '${streak.best} ${streak.unitFor(streak.best)}',
                  icon: Icons.emoji_events_outlined,
                  color: StatusColors.building,
                ),
                StatPill(label: 'Last 7 days', value: percent(last7.rate), color: StatusColors.forRate(last7.rate)),
                StatPill(label: 'Last 30 days', value: percent(last30.rate), color: StatusColors.forRate(last30.rate)),
                StatPill(label: 'All time', value: percent(all?.rate), color: StatusColors.forRate(all?.rate)),
              ],
            ),
          if (last30.numeric != null) ...[
            const SectionHeader('Last 30 days'),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatPill(label: 'Average', value: formatAggregate(habit, last30.numeric!.average)),
                StatPill(label: 'Lowest', value: formatAggregate(habit, last30.numeric!.min)),
                StatPill(label: 'Highest', value: formatAggregate(habit, last30.numeric!.max)),
                StatPill(label: 'Days logged', value: '${last30.numeric!.count}'),
              ],
            ),
          ],
          const SectionHeader('Last 5 weeks'),
          _RecentGrid(habitId: habitId),
        ],
      ),
    );
  }
}

/// Five rows of seven days ending this week; tap a day to edit it.
class _RecentGrid extends ConsumerWidget {
  const _RecentGrid({required this.habitId});

  final String habitId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habit = ref.watch(appDataProvider.select((d) => d.habit(habitId)))!;
    final engine = ref.watch(statsEngineProvider);
    final today = ref.watch(todayProvider);
    final weekStart = engine.weekStartsOn;
    final theme = Theme.of(context);
    final first = addDays(startOfWeek(today, weekStart), -28);

    return Column(
      children: [
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Center(child: Text(weekdayLetter[(weekStart - 1 + i) % 7], style: theme.textTheme.labelSmall)),
              ),
          ],
        ),
        const SizedBox(height: 4),
        for (var w = 0; w < 5; w++)
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final day = addDays(first, w * 7 + i);
                      final status = engine.status(habit, day);
                      final future = day.isAfter(today);
                      final color = status == DayStatus.notScheduled
                          ? theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5)
                          : StatusColors.forStatus(status, theme.colorScheme);
                      return AspectRatio(
                        aspectRatio: 1,
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Material(
                            color: future ? Colors.transparent : color,
                            borderRadius: BorderRadius.circular(8),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: future ? null : () => showEntrySheet(context, habit, dateKey(day)),
                              child: Center(
                                child: Text(
                                  '${day.day}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: status == DayStatus.success || status == DayStatus.fail
                                        ? Colors.white
                                        : theme.colorScheme.onSurfaceVariant,
                                    fontWeight: day == today ? FontWeight.w900 : null,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
