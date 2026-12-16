import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../app/theme.dart';
import '../../domain/models/category.dart';
import '../../domain/models/habit.dart';
import '../../domain/stats/stats_engine.dart';
import '../../domain/utils/dates.dart';
import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import '../entries/entry_sheet.dart';
import '../habits/habit_form_screen.dart';

/// The day currently shown on the Today tab.
class SelectedDayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => ref.watch(todayProvider);

  void set(DateTime d) => state = dayOf(d);
  void shift(int days) => state = addDays(state, days);
}

final selectedDayProvider = NotifierProvider<SelectedDayNotifier, DateTime>(SelectedDayNotifier.new);

class TodayScreen extends ConsumerWidget {
  const TodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appDataProvider);
    final engine = ref.watch(statsEngineProvider);
    final today = ref.watch(todayProvider);
    final day = ref.watch(selectedDayProvider);
    final date = dateKey(day);
    final habits = data.activeHabits;
    final theme = Theme.of(context);

    final planned = habits.where((h) => h.schedule.includesWeekday(day.weekday)).toList();
    final unplanned = habits.where((h) => !h.schedule.includesWeekday(day.weekday)).toList();

    // Progress for the day: planned, scored habits. Times-per-week habits
    // only count when done (a bonus), skipped days are left out.
    var done = 0, total = 0;
    for (final h in planned.where((h) => h.isScored)) {
      final s = engine.status(h, day);
      if (s == DayStatus.skipped) continue;
      if (h.schedule.kind == ScheduleKind.timesPerWeek && s != DayStatus.success) continue;
      total++;
      if (s == DayStatus.success) done++;
    }

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: () => _pickDay(context, ref, day, today),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(friendlyDay(day, today)),
              Text(
                DateFormat('EEEE, d MMMM yyyy').format(day),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Previous day',
            onPressed: () => ref.read(selectedDayProvider.notifier).shift(-1),
            icon: const Icon(Icons.chevron_left),
          ),
          IconButton(
            tooltip: 'Pick a day',
            onPressed: () => _pickDay(context, ref, day, today),
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          IconButton(
            tooltip: 'Next day',
            onPressed: day.isBefore(today) ? () => ref.read(selectedDayProvider.notifier).shift(1) : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      floatingActionButton: day != today
          ? FloatingActionButton.extended(
              heroTag: 'fab-today',
              onPressed: () => ref.read(selectedDayProvider.notifier).set(today),
              icon: const Icon(Icons.today),
              label: const Text('Today'),
            )
          : null,
      body: habits.isEmpty
          ? const _NoHabits()
          : GestureDetector(
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v > 300) ref.read(selectedDayProvider.notifier).shift(-1);
                if (v < -300 && day.isBefore(today)) ref.read(selectedDayProvider.notifier).shift(1);
              },
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                children: [
                  _ProgressCard(done: done, total: total, day: day, today: today),
                  ..._grouped(context, data.categories, planned, date),
                  if (unplanned.isNotEmpty)
                    Theme(
                      data: theme.copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                        title: Text(
                          'Not planned for ${DateFormat('EEEE').format(day)} (${unplanned.length})',
                          style: theme.textTheme.titleSmall,
                        ),
                        children: [for (final h in unplanned) HabitDayTile(habit: h, date: date)],
                      ),
                    ),
                  _DayNoteCard(date: date),
                ],
              ),
            ),
    );
  }

  List<Widget> _grouped(BuildContext context, List<Category> categories, List<Habit> habits, String date) {
    final widgets = <Widget>[];
    final byCat = <String?, List<Habit>>{};
    for (final h in habits) {
      final known = categories.any((c) => c.id == h.categoryId);
      (byCat[known ? h.categoryId : null] ??= []).add(h);
    }
    for (final c in categories) {
      final list = byCat[c.id];
      if (list == null) continue;
      widgets.add(SectionHeader(c.name, color: Color(c.color)));
      widgets.addAll(list.map((h) => HabitDayTile(habit: h, date: date)));
    }
    final none = byCat[null];
    if (none != null) {
      if (categories.isNotEmpty) widgets.add(const SectionHeader('Other'));
      widgets.addAll(none.map((h) => HabitDayTile(habit: h, date: date)));
    }
    return widgets;
  }

  Future<void> _pickDay(BuildContext context, WidgetRef ref, DateTime day, DateTime today) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime(day.year, day.month, day.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(today.year, today.month, today.day),
    );
    if (picked != null) ref.read(selectedDayProvider.notifier).set(picked);
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.done, required this.total, required this.day, required this.today});

  final int done;
  final int total;
  final DateTime day;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rate = total == 0 ? 0.0 : done / total;
    final message = switch (rate) {
      _ when total == 0 => 'Nothing planned. Enjoy the day!',
      1.0 => 'Perfect day! Every habit done. 🎉',
      >= 0.75 => 'Great going — almost there!',
      >= 0.5 => 'More than halfway. Keep it up!',
      > 0 => 'Good start. One habit at a time.',
      _ => day == today ? "Let's make today count." : 'Nothing logged for this day yet.',
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            ProgressRing(
              value: rate,
              size: 72,
              color: StatusColors.forRate(total == 0 ? null : rate),
              child: Text(
                '${(rate * 100).round()}%',
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('$done of $total done', style: theme.textTheme.titleLarge),
                  const SizedBox(height: 4),
                  Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One habit on one day, with a quick input control.
class HabitDayTile extends ConsumerWidget {
  const HabitDayTile({super.key, required this.habit, required this.date});

  final Habit habit;
  final String date;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(statsEngineProvider);
    final theme = Theme.of(context);
    final day = parseKey(date);
    final status = engine.status(habit, day);
    final value = engine.valueOn(habit, date);
    final entry = engine.entry(habit.id, date);
    final streak = habit.trackOnly ? null : engine.streak(habit, until: day);
    final statusColor = StatusColors.forStatus(status, theme.colorScheme);

    final subtitleParts = <String>[
      if (entry?.skipped == true) 'Skipped' else describeGoal(habit),
      if (habit.schedule.kind == ScheduleKind.timesPerWeek) habit.schedule.describe(),
      if (streak != null && streak.current >= 2) '🔥 ${streak.current} ${streak.unit}',
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () {
            if (habit.type == HabitType.boolean) {
              toggleBoolean(ref, habit, date);
            } else {
              showEntrySheet(context, habit, date);
            }
          },
          onLongPress: () => showEntrySheet(context, habit, date),
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: statusColor, width: 4)),
            ),
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              children: [
                HabitAvatar(habit),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        habit.name,
                        style: theme.textTheme.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        subtitleParts.join(' · '),
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if ((entry?.note ?? '').isNotEmpty)
                        Text(
                          '📝 ${entry!.note}',
                          style: theme.textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _trailing(context, ref, value, status),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _trailing(BuildContext context, WidgetRef ref, Object? value, DayStatus status) {
    final theme = Theme.of(context);
    switch (habit.type) {
      case HabitType.boolean:
        final color = value == true
            ? StatusColors.success
            : value == false
            ? StatusColors.fail
            : theme.colorScheme.outline;
        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: value == null ? Colors.transparent : color,
              border: Border.all(color: color, width: 2),
            ),
            child: value == null
                ? null
                : Icon(value == true ? Icons.check : Icons.close, color: Colors.white, size: 22),
          ),
        );
      case HabitType.number:
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: value is num && value > 0 ? () => stepNumber(ref, habit, date, -1) : null,
              icon: const Icon(Icons.remove_circle_outline),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 28),
              child: Text(
                value is num ? formatNumber(value.toDouble(), maxDecimals: 1) : '–',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => stepNumber(ref, habit, date, 1),
              icon: const Icon(Icons.add_circle),
              color: theme.colorScheme.primary,
            ),
          ],
        );
      default:
        final text = value == null ? (habit.type == HabitType.computed ? '—' : 'Add') : formatValue(habit, value);
        final hasValue = value != null;
        return Container(
          constraints: const BoxConstraints(maxWidth: 130),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          margin: const EdgeInsets.only(right: 4),
          decoration: BoxDecoration(
            color: hasValue
                ? StatusColors.forStatus(status, theme.colorScheme).withValues(alpha: 0.15)
                : theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: hasValue ? null : theme.colorScheme.primary,
            ),
          ),
        );
    }
  }
}

class _DayNoteCard extends ConsumerWidget {
  const _DayNoteCard({required this.date});

  final String date;

  static const moods = ['😞', '🙁', '😐', '🙂', '😄'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final note = ref.watch(appDataProvider.select((d) => d.dayNotes[date]));
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('How was your day?', style: theme.textTheme.titleMedium),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < moods.length; i++)
                    InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => ref
                          .read(appDataProvider.notifier)
                          .setDayNote(DayNote(date: date, mood: note?.mood == i + 1 ? null : i + 1, note: note?.note)),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: note?.mood == i + 1 ? theme.colorScheme.primaryContainer : Colors.transparent,
                        ),
                        child: Opacity(
                          opacity: note?.mood == null || note?.mood == i + 1 ? 1 : 0.4,
                          child: Text(moods[i], style: const TextStyle(fontSize: 28)),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              InkWell(
                onTap: () => _editNote(context, ref, note),
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Icon(Icons.edit_note, color: theme.colorScheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          (note?.note ?? '').isEmpty ? 'Add a note about today…' : note!.note!,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: (note?.note ?? '').isEmpty ? theme.colorScheme.onSurfaceVariant : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editNote(BuildContext context, WidgetRef ref, DayNote? note) async {
    final controller = TextEditingController(text: note?.note ?? '');
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Day note'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLines: 5,
          minLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(hintText: 'What went well? What got in the way?'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (result != null) {
      await ref
          .read(appDataProvider.notifier)
          .setDayNote(DayNote(date: date, mood: note?.mood, note: result.trim().isEmpty ? null : result.trim()));
    }
  }
}

class _NoHabits extends ConsumerWidget {
  const _NoHabits();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return EmptyState(
      icon: Icons.self_improvement,
      title: 'Start tracking your habits',
      message:
          'Use the starter set based on your Excel sheet (sleep, exercise, phone usage, reading…) '
          'or create your own habits.',
      action: Column(
        children: [
          FilledButton.icon(
            onPressed: () => ref.read(appDataProvider.notifier).installDefaultTemplate(),
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Use starter habits'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const HabitFormScreen())),
            icon: const Icon(Icons.add),
            label: const Text('Create a habit'),
          ),
        ],
      ),
    );
  }
}
