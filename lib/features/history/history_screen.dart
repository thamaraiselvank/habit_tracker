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
import '../entries/entry_sheet.dart';

class _MonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final t = ref.watch(todayProvider);
    return DateTime.utc(t.year, t.month, 1);
  }

  void shift(int months) => state = DateTime.utc(state.year, state.month + months, 1);
}

final _monthProvider = NotifierProvider<_MonthNotifier, DateTime>(_MonthNotifier.new);

/// Spreadsheet-style grid: one row per day, one column per habit,
/// like the original Excel sheet. Tap a cell to edit it.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});

  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  static const _dateWidth = 68.0;
  static const _cellWidth = 70.0;
  static const _rowHeight = 44.0;
  static const _headerHeight = 64.0;

  final _left = ScrollController();
  final _right = ScrollController();

  @override
  void initState() {
    super.initState();
    _right.addListener(() {
      if (_left.hasClients && _left.offset != _right.offset) _left.jumpTo(_right.offset);
    });
  }

  @override
  void dispose() {
    _left.dispose();
    _right.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appDataProvider);
    final engine = ref.watch(statsEngineProvider);
    final today = ref.watch(todayProvider);
    final month = ref.watch(_monthProvider);
    final theme = Theme.of(context);
    final habits = data.activeHabits;

    final lastOfMonth = DateTime.utc(month.year, month.month + 1, 0);
    final end = lastOfMonth.isAfter(today) ? today : lastOfMonth;
    final days = end.isBefore(month) ? <DateTime>[] : DateRange(month, end).days.toList().reversed.toList();
    final isCurrentMonth = month.year == today.year && month.month == today.month;

    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            onPressed: () => ref.read(_monthProvider.notifier).shift(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Center(child: Text(DateFormat('MMM yyyy').format(month), style: theme.textTheme.titleMedium)),
          IconButton(
            onPressed: isCurrentMonth ? null : () => ref.read(_monthProvider.notifier).shift(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      body: habits.isEmpty
          ? const EmptyState(
              icon: Icons.grid_on,
              title: 'Nothing to show yet',
              message: 'Add habits and log a few days to see them here.',
            )
          : days.isEmpty
          ? const EmptyState(icon: Icons.event_busy, title: 'No days', message: 'This month is in the future.')
          : Column(
              children: [
                const _Legend(),
                Expanded(
                  child: Row(
                    children: [
                      SizedBox(
                        width: _dateWidth,
                        child: Column(
                          children: [
                            SizedBox(
                              height: _headerHeight,
                              child: Center(child: Text('Day', style: theme.textTheme.labelMedium)),
                            ),
                            Expanded(
                              child: ListView.builder(
                                controller: _left,
                                physics: const NeverScrollableScrollPhysics(),
                                itemExtent: _rowHeight,
                                itemCount: days.length,
                                itemBuilder: (_, i) => _DateCell(day: days[i], today: today),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: SizedBox(
                            width: _cellWidth * habits.length,
                            child: Column(
                              children: [
                                SizedBox(
                                  height: _headerHeight,
                                  child: Row(
                                    children: [for (final h in habits) _HeaderCell(habit: h, width: _cellWidth)],
                                  ),
                                ),
                                Expanded(
                                  child: ListView.builder(
                                    controller: _right,
                                    itemExtent: _rowHeight,
                                    itemCount: days.length,
                                    itemBuilder: (_, i) => Row(
                                      children: [
                                        for (final h in habits)
                                          _ValueCell(habit: h, day: days[i], engine: engine, width: _cellWidth),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget item(Color c, String label) => Padding(
      padding: const EdgeInsets.only(right: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(label, style: theme.textTheme.labelSmall),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Wrap(
        runSpacing: 4,
        children: [
          item(StatusColors.success, 'Goal met'),
          item(StatusColors.fail, 'Missed'),
          item(StatusColors.neutral, 'Skipped'),
          item(theme.colorScheme.primary.withValues(alpha: 0.35), 'Tracked'),
        ],
      ),
    );
  }
}

class _DateCell extends StatelessWidget {
  const _DateCell({required this.day, required this.today});

  final DateTime day;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isToday = day == today;
    final weekend = day.weekday >= 6;
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4))),
      ),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${day.day}',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: isToday ? theme.colorScheme.primary : null,
            ),
          ),
          Text(
            weekdayShort[day.weekday - 1],
            style: theme.textTheme.labelSmall?.copyWith(
              color: weekend ? theme.colorScheme.tertiary : theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _HeaderCell extends StatelessWidget {
  const _HeaderCell({required this.habit, required this.width});

  final Habit habit;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      width: width,
      child: Tooltip(
        message: habit.name,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(habit.icon ?? '', style: const TextStyle(fontSize: 18)),
              Text(
                habit.name,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(height: 1.1),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ValueCell extends StatelessWidget {
  const _ValueCell({required this.habit, required this.day, required this.engine, required this.width});

  final Habit habit;
  final DateTime day;
  final StatsEngine engine;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = dateKey(day);
    final status = engine.status(habit, day);
    final value = engine.valueOn(habit, key);
    final skipped = engine.entry(habit.id, key)?.skipped == true;
    final color = switch (status) {
      DayStatus.notScheduled ||
      DayStatus.pending ||
      DayStatus.optional => value == null ? Colors.transparent : theme.colorScheme.primary.withValues(alpha: 0.12),
      _ => StatusColors.forStatus(status, theme.colorScheme).withValues(alpha: 0.22),
    };
    final text = skipped ? 'skip' : formatValueShort(habit, value);
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.all(1.5),
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(onTap: () => showEntrySheet(context, habit, key), child: _cellText(theme, status, text)),
        ),
      ),
    );
  }

  Widget _cellText(ThemeData theme, DayStatus status, String text) {
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: habit.type == HabitType.boolean ? FontWeight.w800 : FontWeight.w600,
          color: status == DayStatus.success && habit.type == HabitType.boolean
              ? StatusColors.success
              : status == DayStatus.fail && habit.type == HabitType.boolean
              ? StatusColors.fail
              : null,
        ),
      ),
    );
  }
}
