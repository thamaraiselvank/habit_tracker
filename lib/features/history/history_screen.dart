import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/app.dart';
import '../../app/theme.dart';
import '../../domain/models/habit.dart';
import '../../domain/stats/stats_engine.dart';
import '../../domain/utils/dates.dart';
import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import '../entries/entry_sheet.dart';
import '../insights/charts.dart';
import '../insights/habit_detail_screen.dart';
import '../today/today_screen.dart';

class _MonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    final t = ref.watch(todayProvider);
    return DateTime.utc(t.year, t.month, 1);
  }

  void shift(int months) => state = DateTime.utc(state.year, state.month + months, 1);
}

final _monthProvider = NotifierProvider<_MonthNotifier, DateTime>(_MonthNotifier.new);

enum HistoryView {
  calendar('Calendar', Icons.calendar_month_outlined),
  habits('Habits', Icons.view_agenda_outlined),
  table('Table', Icons.table_chart_outlined);

  const HistoryView(this.label, this.icon);
  final String label;
  final IconData icon;
}

class _ViewNotifier extends Notifier<HistoryView> {
  @override
  HistoryView build() => HistoryView.calendar;

  void set(HistoryView v) => state = v;
}

final _viewProvider = NotifierProvider<_ViewNotifier, HistoryView>(_ViewNotifier.new);

/// Day picked on the calendar; null means "the default for this month"
/// (today in the current month, otherwise the month's last day).
class _PickedDayNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() {
    ref.watch(_monthProvider);
    return null;
  }

  void set(DateTime d) => state = d;
}

final _pickedDayProvider = NotifierProvider<_PickedDayNotifier, DateTime?>(_PickedDayNotifier.new);

/// The month being shown, clipped to today.
class _Month {
  _Month(this.first, DateTime today) : last = DateTime.utc(first.year, first.month + 1, 0) {
    final end = last.isAfter(today) ? today : last;
    elapsed = end.isBefore(first) ? null : DateRange(first, end);
    isCurrent = first.year == today.year && first.month == today.month;
  }

  final DateTime first;
  final DateTime last;

  /// Days of the month up to today; null for a future month.
  late final DateRange? elapsed;
  late final bool isCurrent;

  DateRange get full => DateRange(first, last);
}

/// History of past days: a calendar with a score per day, a compact strip
/// per habit, or the spreadsheet-style table.
class HistoryScreen extends ConsumerWidget {
  const HistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(appDataProvider.select((d) => d.activeHabits));
    final today = ref.watch(todayProvider);
    final month = _Month(ref.watch(_monthProvider), today);
    final view = ref.watch(_viewProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('History'),
        actions: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: () => ref.read(_monthProvider.notifier).shift(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          Center(child: Text(DateFormat('MMM yyyy').format(month.first), style: theme.textTheme.titleMedium)),
          IconButton(
            tooltip: 'Next month',
            onPressed: month.isCurrent ? null : () => ref.read(_monthProvider.notifier).shift(1),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      body: habits.isEmpty
          ? const EmptyState(
              icon: Icons.calendar_month_outlined,
              title: 'Nothing to show yet',
              message: 'Add habits and log a few days to see them here.',
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<HistoryView>(
                      segments: [
                        for (final v in HistoryView.values)
                          ButtonSegment(value: v, label: Text(v.label), icon: Icon(v.icon, size: 18)),
                      ],
                      selected: {view},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => ref.read(_viewProvider.notifier).set(s.first),
                    ),
                  ),
                ),
                Expanded(
                  child: GestureDetector(
                    // Swipe left / right to change month (not in the table, which scrolls sideways).
                    onHorizontalDragEnd: view == HistoryView.table
                        ? null
                        : (d) {
                            final v = d.primaryVelocity ?? 0;
                            if (v > 300) ref.read(_monthProvider.notifier).shift(-1);
                            if (v < -300 && !month.isCurrent) ref.read(_monthProvider.notifier).shift(1);
                          },
                    child: switch (view) {
                      HistoryView.calendar => _CalendarView(month: month, habits: habits),
                      HistoryView.habits => _HabitsView(month: month, habits: habits),
                      HistoryView.table => _TableView(month: month, habits: habits),
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

// ------------------------------------------------------------------ calendar

class _CalendarView extends ConsumerWidget {
  const _CalendarView({required this.month, required this.habits});

  final _Month month;
  final List<Habit> habits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(statsEngineProvider);
    final today = engine.today;
    final picked = ref.watch(_pickedDayProvider);
    final selected = picked ?? (month.isCurrent ? today : month.last);
    final summary = month.elapsed == null ? null : engine.periodSummary(month.elapsed!);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        if (summary != null) _MonthSummaryCard(month: month, summary: summary),
        const SizedBox(height: 12),
        _MonthCalendar(month: month, selected: selected, onSelect: (d) => ref.read(_pickedDayProvider.notifier).set(d)),
        const SizedBox(height: 12),
        if (!selected.isAfter(today)) _DayDetailCard(day: selected, habits: habits),
      ],
    );
  }
}

class _MonthSummaryCard extends StatelessWidget {
  const _MonthSummaryCard({required this.month, required this.summary});

  final _Month month;
  final PeriodSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = month.elapsed!.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ProgressRing(
                  value: summary.score ?? 0,
                  size: 64,
                  stroke: 7,
                  color: StatusColors.forRate(summary.score),
                  child: Text(
                    percent(summary.score),
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(DateFormat('MMMM yyyy').format(month.first), style: theme.textTheme.titleMedium),
                      Text(
                        month.isCurrent ? 'So far this month' : 'Whole month',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: StatPill(
                    label: 'Perfect days',
                    value: '${summary.perfectDays}',
                    icon: Icons.star_rounded,
                    color: StatusColors.success,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatPill(
                    label: 'Days logged',
                    value: '${summary.daysLogged}/$days',
                    icon: Icons.edit_calendar_outlined,
                    color: StatusColors.building,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatPill(
                    label: 'Best run',
                    value: '${summary.bestPerfectRun}',
                    icon: Icons.local_fire_department,
                    color: StatusColors.warning,
                  ),
                ),
              ],
            ),
            if (summary.scoredDays > 0) ...[const SizedBox(height: 14), DayQualityBar(summary: summary)],
          ],
        ),
      ),
    );
  }
}

class _MonthCalendar extends ConsumerWidget {
  const _MonthCalendar({required this.month, required this.selected, required this.onSelect});

  final _Month month;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(statsEngineProvider);
    final notes = ref.watch(appDataProvider.select((d) => d.dayNotes));
    final theme = Theme.of(context);
    final weekStart = engine.weekStartsOn;
    final gridStart = startOfWeek(month.first, weekStart);
    final weeks = (daysBetween(gridStart, month.last) ~/ 7) + 1;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        child: Column(
          children: [
            Row(
              children: [
                for (var i = 0; i < 7; i++)
                  Expanded(
                    child: Center(
                      child: Text(
                        weekdayShort[(weekStart - 1 + i) % 7],
                        style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (var w = 0; w < weeks; w++)
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final d = addDays(gridStart, w * 7 + i);
                          if (d.month != month.first.month) return const SizedBox(height: 52);
                          final future = d.isAfter(engine.today);
                          final note = notes[dateKey(d)];
                          return _CalendarDay(
                            day: d,
                            score: future ? null : engine.dayScore(d).score,
                            future: future,
                            isToday: d == engine.today,
                            selected: d == selected,
                            hasNote: note != null && !note.isEmpty,
                            onTap: future ? null : () => onSelect(d),
                          );
                        },
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 4),
            Text(
              'Ring = share of planned habits done · solid green = perfect day',
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalendarDay extends StatelessWidget {
  const _CalendarDay({
    required this.day,
    required this.score,
    required this.future,
    required this.isToday,
    required this.selected,
    required this.hasNote,
    required this.onTap,
  });

  final DateTime day;
  final double? score;
  final bool future;
  final bool isToday;
  final bool selected;
  final bool hasNote;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final perfect = score != null && score! >= 1;
    final number = Text(
      '${day.day}',
      style: theme.textTheme.labelLarge?.copyWith(
        fontWeight: isToday || perfect ? FontWeight.w800 : FontWeight.w600,
        color: future
            ? scheme.onSurfaceVariant.withValues(alpha: 0.4)
            : perfect
            ? Colors.white
            : isToday
            ? scheme.primary
            : null,
      ),
    );
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: selected ? scheme.primaryContainer : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            height: 48,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (perfect)
                  Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(color: StatusColors.success, shape: BoxShape.circle),
                    child: number,
                  )
                else
                  ProgressRing(
                    value: score ?? 0,
                    size: 34,
                    stroke: 3.5,
                    color: StatusColors.forRate(score),
                    child: number,
                  ),
                SizedBox(
                  height: 8,
                  child: hasNote
                      ? Center(
                          child: Container(
                            width: 4,
                            height: 4,
                            decoration: BoxDecoration(color: scheme.tertiary, shape: BoxShape.circle),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DayDetailCard extends ConsumerWidget {
  const _DayDetailCard({required this.day, required this.habits});

  final DateTime day;
  final List<Habit> habits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(statsEngineProvider);
    final note = ref.watch(appDataProvider.select((d) => d.dayNotes[dateKey(day)]));
    final theme = Theme.of(context);
    final key = dateKey(day);
    var done = 0, planned = 0;

    final scored = <Habit>[], tracked = <Habit>[];
    var notPlanned = 0;
    for (final h in habits) {
      final s = engine.status(h, day);
      final value = engine.valueOn(h, key);
      if (s == DayStatus.notScheduled && value == null) {
        notPlanned++;
      } else if (h.trackOnly) {
        tracked.add(h);
      } else {
        scored.add(h);
        if (s == DayStatus.success) done++;
        if (s == DayStatus.success || s == DayStatus.fail || s == DayStatus.missed || s == DayStatus.pending) {
          planned++;
        }
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(DateFormat('EEEE, d MMMM').format(day), style: theme.textTheme.titleMedium),
                      Text(
                        planned == 0 ? 'Nothing planned' : '$done of $planned done',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    ref.read(selectedDayProvider.notifier).set(day);
                    ref.read(homeTabProvider.notifier).select(0);
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit day'),
                ),
              ],
            ),
            if (note != null && !note.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8, right: 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.tertiaryContainer.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    [
                      if (note.mood != null) moodEmojis[note.mood! - 1],
                      if (note.note != null && note.note!.trim().isNotEmpty) note.note!.trim(),
                    ].join('  '),
                  ),
                ),
              ),
            const SizedBox(height: 4),
            for (final h in scored) _DayHabitRow(habit: h, day: day),
            if (tracked.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 2),
                child: Text(
                  'Tracked values',
                  style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
              for (final h in tracked) _DayHabitRow(habit: h, day: day),
            ],
            if (notPlanned > 0)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(
                  '$notPlanned not planned for this day',
                  style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DayHabitRow extends ConsumerWidget {
  const _DayHabitRow({required this.habit, required this.day});

  final Habit habit;
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(statsEngineProvider);
    final theme = Theme.of(context);
    final key = dateKey(day);
    final status = engine.status(habit, day);
    final value = engine.valueOn(habit, key);
    final skipped = engine.entry(habit.id, key)?.skipped == true;
    final text = skipped ? 'Skipped' : (value == null ? 'Not logged' : formatValue(habit, value));
    final (icon, color) = switch (status) {
      DayStatus.success => (Icons.check_circle, StatusColors.success),
      DayStatus.fail => (Icons.cancel, StatusColors.fail),
      DayStatus.missed => (Icons.radio_button_unchecked, StatusColors.fail),
      DayStatus.skipped => (Icons.remove_circle_outline, StatusColors.neutral),
      DayStatus.trackOnly => (Icons.circle, theme.colorScheme.primary.withValues(alpha: value == null ? 0.2 : 0.6)),
      _ => (Icons.radio_button_unchecked, theme.colorScheme.outlineVariant),
    };
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => showEntrySheet(context, habit, key),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            HabitAvatar(habit, size: 32),
            const SizedBox(width: 12),
            Expanded(
              child: Text(habit.name, style: theme.textTheme.bodyMedium, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 130),
              child: Text(
                text,
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: value == null ? FontWeight.w400 : FontWeight.w600,
                  color: value == null || skipped ? theme.colorScheme.onSurfaceVariant : null,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 8),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- habit strips

class _HabitsView extends ConsumerWidget {
  const _HabitsView({required this.month, required this.habits});

  final _Month month;
  final List<Habit> habits;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(statsEngineProvider);
    final theme = Theme.of(context);
    if (month.elapsed == null) {
      return const EmptyState(icon: Icons.event_busy, title: 'No days', message: 'This month is in the future.');
    }
    final scored = habits.where((h) => h.isScored).toList();
    final tracked = habits.where((h) => !h.isScored).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Each square is one day of ${DateFormat('MMMM').format(month.first)}. Tap a habit for its full story.',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
        for (final h in scored) _HabitMonthCard(habit: h, month: month, engine: engine),
        if (tracked.isNotEmpty) ...[
          const SectionHeader('Tracked values'),
          for (final h in tracked) _HabitMonthCard(habit: h, month: month, engine: engine),
        ],
      ],
    );
  }
}

class _HabitMonthCard extends StatelessWidget {
  const _HabitMonthCard({required this.habit, required this.month, required this.engine});

  final Habit habit;
  final _Month month;
  final StatsEngine engine;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stats = engine.rangeStats(habit, month.elapsed!);
    final streak = engine.streak(habit, until: month.elapsed!.end);
    final String headline;
    final Color headlineColor;
    final String sub;
    if (habit.trackOnly) {
      final n = stats.numeric;
      headline = n == null ? '—' : formatAggregate(habit, n.average);
      headlineColor = theme.colorScheme.primary;
      final logged = month.elapsed!.keys.where((k) => engine.valueOn(habit, k) != null).length;
      sub = n == null ? '$logged days logged' : 'average · $logged days logged';
    } else {
      headline = percent(stats.rate);
      headlineColor = StatusColors.forRate(stats.rate);
      sub = stats.rate == null
          ? 'No planned days yet'
          : '${stats.success} of ${stats.attempts} done'
                '${streak.current >= 2 ? ' · 🔥 ${streak.current} ${streak.unit}' : ''}';
    }

    Color colorFor(DateTime d) {
      if (d.isAfter(engine.today)) return Colors.transparent;
      final s = engine.status(habit, d);
      if (s == DayStatus.trackOnly) {
        return engine.valueOn(habit, dateKey(d)) == null
            ? theme.colorScheme.surfaceContainerHighest
            : theme.colorScheme.primary.withValues(alpha: 0.7);
      }
      if (s == DayStatus.notScheduled || s == DayStatus.optional || s == DayStatus.pending) {
        return theme.colorScheme.surfaceContainerHighest;
      }
      return StatusColors.forStatus(s, theme.colorScheme);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () =>
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitDetailScreen(habitId: habit.id))),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                Row(
                  children: [
                    HabitAvatar(habit, size: 34),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(habit.name, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
                          Text(
                            sub,
                            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      headline,
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800, color: headlineColor),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final d in month.full.days)
                      Expanded(
                        child: Container(
                          height: 16,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: colorFor(d),
                            borderRadius: BorderRadius.circular(3),
                            border: d.isAfter(engine.today)
                                ? Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5))
                                : d == engine.today
                                ? Border.all(color: theme.colorScheme.onSurface, width: 1.2)
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                DefaultTextStyle(
                  style: theme.textTheme.labelSmall!.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  child: Row(
                    children: [
                      const Text('1'),
                      const Spacer(),
                      Text('15 ${DateFormat('MMM').format(month.first)}'),
                      const Spacer(),
                      Text('${month.last.day}'),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------- table

/// Spreadsheet-style grid like the original Excel sheet: one row per day,
/// one column per habit. Tap a cell to edit it.
class _TableView extends ConsumerStatefulWidget {
  const _TableView({required this.month, required this.habits});

  final _Month month;
  final List<Habit> habits;

  @override
  ConsumerState<_TableView> createState() => _TableViewState();
}

class _TableViewState extends ConsumerState<_TableView> {
  static const _dateWidth = 60.0;
  static const _cellWidth = 66.0;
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
    final engine = ref.watch(statsEngineProvider);
    final theme = Theme.of(context);
    final habits = widget.habits;
    final elapsed = widget.month.elapsed;
    if (elapsed == null) {
      return const EmptyState(icon: Icons.event_busy, title: 'No days', message: 'This month is in the future.');
    }
    final days = elapsed.days.toList().reversed.toList();

    return Row(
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
                  itemBuilder: (_, i) => _DateCell(day: days[i], today: engine.today),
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
                          for (final h in habits) _ValueCell(habit: h, day: days[i], engine: engine, width: _cellWidth),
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
    final isBool = habit.type == HabitType.boolean;
    return SizedBox(
      width: width,
      child: Padding(
        padding: const EdgeInsets.all(1.5),
        child: Material(
          color: color,
          borderRadius: BorderRadius.circular(6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showEntrySheet(context, habit, key),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: isBool ? FontWeight.w800 : FontWeight.w600,
                  color: isBool && status == DayStatus.success
                      ? StatusColors.success
                      : isBool && status == DayStatus.fail
                      ? StatusColors.fail
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
