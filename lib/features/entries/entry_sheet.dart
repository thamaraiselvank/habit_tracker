import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/models/habit.dart';
import '../../domain/utils/dates.dart';
import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';

/// Opens the editor for one habit on one day.
Future<void> showEntrySheet(BuildContext context, Habit habit, String date) {
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (_) => EntrySheet(habit: habit, date: date),
  );
}

class EntrySheet extends ConsumerStatefulWidget {
  const EntrySheet({super.key, required this.habit, required this.date});

  final Habit habit;
  final String date;

  @override
  ConsumerState<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends ConsumerState<EntrySheet> {
  late Object? _value;
  final _number = TextEditingController();
  final _hours = TextEditingController();
  final _minutes = TextEditingController();
  final _text = TextEditingController();
  final _note = TextEditingController();

  Habit get habit => widget.habit;

  @override
  void initState() {
    super.initState();
    final entry = ref.read(appDataProvider.notifier).entry(habit.id, widget.date);
    _value = entry?.value;
    _note.text = entry?.note ?? '';
    final v = _value;
    switch (habit.type) {
      case HabitType.number:
        if (v is num) _number.text = formatNumber(v.toDouble());
      case HabitType.duration:
        if (v is num) {
          _hours.text = (v.round() ~/ 60).toString();
          _minutes.text = (v.round() % 60).toString();
        }
      case HabitType.text:
        if (v is String) _text.text = v;
      default:
        break;
    }
  }

  @override
  void dispose() {
    for (final c in [_number, _hours, _minutes, _text, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Object? _collect() {
    switch (habit.type) {
      case HabitType.number:
        return parseValue(HabitType.number, _number.text);
      case HabitType.duration:
        final h = int.tryParse(_hours.text.trim()) ?? 0;
        final m = int.tryParse(_minutes.text.trim()) ?? 0;
        if (_hours.text.trim().isEmpty && _minutes.text.trim().isEmpty) return null;
        return (h * 60 + m).toDouble();
      case HabitType.text:
        return parseValue(HabitType.text, _text.text);
      default:
        return _value;
    }
  }

  Future<void> _save() async {
    final notifier = ref.read(appDataProvider.notifier);
    if (habit.type != HabitType.computed) {
      await notifier.setValue(habit.id, widget.date, _collect());
      await notifier.setNote(habit.id, widget.date, _note.text);
    }
    if (mounted) Navigator.pop(context);
  }

  Future<void> _skip() async {
    await ref.read(appDataProvider.notifier).setSkipped(habit.id, widget.date, true);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _clear() async {
    final n = ref.read(appDataProvider.notifier);
    await n.setSkipped(habit.id, widget.date, false);
    await n.setValue(habit.id, widget.date, null);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final engine = ref.watch(statsEngineProvider);
    final entry = ref.watch(appDataProvider.select((d) => d.entries[habit.id]?[widget.date]));
    final day = parseKey(widget.date);
    final isComputed = habit.type == HabitType.computed;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                HabitAvatar(habit, size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(habit.name, style: theme.textTheme.titleLarge),
                      Text(
                        '${DateFormat('EEE, d MMM yyyy').format(day)} · ${describeGoal(habit)}',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (entry?.skipped == true)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  'This day is marked as skipped.',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            const SizedBox(height: 20),
            if (isComputed)
              Text(
                'Calculated automatically: ${formatValue(habit, engine.valueOn(habit, widget.date))}',
                style: theme.textTheme.titleMedium,
              )
            else
              _editor(context),
            if (!isComputed) ...[
              const SizedBox(height: 16),
              TextField(
                controller: _note,
                decoration: const InputDecoration(labelText: 'Note (optional)', isDense: true),
                maxLines: 2,
                minLines: 1,
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: _skip,
                    icon: const Icon(Icons.skip_next_outlined),
                    label: const Text('Skip day'),
                  ),
                  TextButton(onPressed: _clear, child: const Text('Clear')),
                  const Spacer(),
                  FilledButton(onPressed: _save, child: const Text('Save')),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _editor(BuildContext context) {
    switch (habit.type) {
      case HabitType.boolean:
        return SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Done'), icon: Icon(Icons.check)),
            ButtonSegment(value: false, label: Text('Not done'), icon: Icon(Icons.close)),
          ],
          emptySelectionAllowed: true,
          selected: {if (_value is bool) _value as bool},
          onSelectionChanged: (s) => setState(() => _value = s.isEmpty ? null : s.first),
        );
      case HabitType.number:
        return Row(
          children: [
            IconButton.filledTonal(onPressed: () => _step(-1), icon: const Icon(Icons.remove)),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _number,
                autofocus: _number.text.isEmpty,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(suffixText: habit.unit),
              ),
            ),
            const SizedBox(width: 12),
            IconButton.filledTonal(onPressed: () => _step(1), icon: const Icon(Icons.add)),
          ],
        );
      case HabitType.duration:
        return Row(
          children: [
            Expanded(
              child: TextField(
                controller: _hours,
                autofocus: _hours.text.isEmpty,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Hours'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: _minutes,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Minutes'),
              ),
            ),
          ],
        );
      case HabitType.time:
        final v = _value;
        return Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 18)),
                onPressed: _pickTime,
                icon: const Icon(Icons.schedule),
                label: Text(
                  v is num ? formatClock(v.toDouble()) : 'Pick a time',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
            ),
            const SizedBox(width: 12),
            FilledButton.tonal(
              onPressed: () {
                final now = TimeOfDay.now();
                setState(() => _value = (now.hour * 60 + now.minute).toDouble());
              },
              child: const Text('Now'),
            ),
          ],
        );
      case HabitType.text:
        return TextField(
          controller: _text,
          autofocus: _text.text.isEmpty,
          maxLines: 4,
          minLines: 2,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Value', hintText: 'e.g. Inception, Interstellar'),
        );
      case HabitType.computed:
        return const SizedBox.shrink();
    }
  }

  void _step(double delta) {
    final current = double.tryParse(_number.text.replaceAll(',', '.')) ?? 0;
    final next = (current + delta).clamp(0, double.infinity).toDouble();
    setState(() => _number.text = formatNumber(next));
  }

  Future<void> _pickTime() async {
    final v = _value;
    final initial = v is num ? TimeOfDay(hour: v.round() ~/ 60 % 24, minute: v.round() % 60) : TimeOfDay.now();
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked != null) setState(() => _value = (picked.hour * 60 + picked.minute).toDouble());
  }
}

/// Quick action used by list tiles: toggles a yes/no habit.
Future<void> toggleBoolean(WidgetRef ref, Habit habit, String date) async {
  final entry = ref.read(appDataProvider.notifier).entry(habit.id, date);
  final current = entry?.value;
  // Cycle: empty → done → not done → empty.
  final next = switch (current) {
    null => true,
    true => false,
    _ => null,
  };
  await ref.read(appDataProvider.notifier).setValue(habit.id, date, next);
}

/// Quick action used by list tiles: adds [delta] to a number habit.
Future<void> stepNumber(WidgetRef ref, Habit habit, String date, double delta) async {
  final entry = ref.read(appDataProvider.notifier).entry(habit.id, date);
  final current = entry?.value is num ? (entry!.value as num).toDouble() : 0.0;
  final next = (current + delta).clamp(0, double.infinity).toDouble();
  await ref.read(appDataProvider.notifier).setValue(habit.id, date, next);
}

String friendlyDay(DateTime day, DateTime today) {
  final diff = daysBetween(day, today);
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  if (diff == -1) return 'Tomorrow';
  return DateFormat('EEE, d MMM').format(day);
}
