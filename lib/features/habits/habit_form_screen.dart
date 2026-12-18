import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../domain/models/habit.dart';
import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import 'categories_sheet.dart';

const _emojiSuggestions = [
  '💪',
  '🏃',
  '🚶',
  '🧘',
  '📖',
  '💧',
  '🍎',
  '🥗',
  '😴',
  '⏰',
  '📵',
  '📱',
  '🍵',
  '☕',
  '🧴',
  '🪥',
  '🌙',
  '☀️',
  '💼',
  '💻',
  '🎬',
  '🎵',
  '✍️',
  '🙏',
  '💊',
  '🚭',
  '🍺',
  '💰',
  '🧹',
  '🧑‍🤝‍🧑',
];

class HabitFormScreen extends ConsumerStatefulWidget {
  const HabitFormScreen({super.key, this.habit});

  /// The habit to edit; null to create a new one.
  final Habit? habit;

  @override
  ConsumerState<HabitFormScreen> createState() => _HabitFormScreenState();
}

class _HabitFormScreenState extends ConsumerState<HabitFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _icon;
  late final TextEditingController _unit;
  late final TextEditingController _goalNumber;
  late final TextEditingController _goalNumberMax;

  late HabitType _type;
  late int _color;
  String? _categoryId;
  bool _hasGoal = false;
  GoalOperator _operator = GoalOperator.atLeast;
  double? _target;
  double? _targetMax;
  late ScheduleKind _scheduleKind;
  late Set<int> _days;
  late int _timesPerWeek;
  bool _trackOnly = false;
  String _durationUnit = 'min';
  String? _fromId;
  String? _toId;

  bool get _editing => widget.habit != null;

  @override
  void initState() {
    super.initState();
    final h = widget.habit;
    _name = TextEditingController(text: h?.name ?? '');
    _icon = TextEditingController(text: h?.icon ?? '');
    _type = h?.type ?? HabitType.boolean;
    _unit = TextEditingController(text: _type == HabitType.number ? (h?.unit ?? '') : '');
    _durationUnit = _type == HabitType.duration && h?.unit == 'h' ? 'h' : 'min';
    _color = h?.color ?? habitPalette[ref.read(appDataProvider).habits.length % habitPalette.length];
    _categoryId = h?.categoryId;
    _hasGoal = h?.goal != null;
    _operator = h?.goal?.operator ?? GoalOperator.atLeast;
    _target = h?.goal?.target;
    _targetMax = h?.goal?.targetMax;
    _goalNumber = TextEditingController(text: _target == null ? '' : formatNumber(_target!));
    _goalNumberMax = TextEditingController(text: _targetMax == null ? '' : formatNumber(_targetMax!));
    final s = h?.schedule ?? const Schedule.daily();
    _scheduleKind = s.kind;
    _days = s.kind == ScheduleKind.weekdays ? s.days.toSet() : {1, 2, 3, 4, 5};
    _timesPerWeek = s.kind == ScheduleKind.timesPerWeek ? s.timesPerWeek : 3;
    _trackOnly = h?.trackOnly ?? false;
    _fromId = h?.formula?.fromHabitId;
    _toId = h?.formula?.toHabitId;
  }

  @override
  void dispose() {
    for (final c in [_name, _icon, _unit, _goalNumber, _goalNumberMax]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _supportsGoal => _type != HabitType.boolean && _type != HabitType.text;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appDataProvider);
    final theme = Theme.of(context);
    final hasEntries = _editing && (data.entries[widget.habit!.id]?.isNotEmpty ?? false);
    final timeHabits = data.habits.where((h) => h.type == HabitType.time && !h.archived).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit habit' : 'New habit'),
        actions: [
          if (_editing)
            PopupMenuButton<String>(
              onSelected: (v) => v == 'archive' ? _toggleArchive() : _delete(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: 'archive',
                  child: Text(widget.habit!.archived ? 'Restore from archive' : 'Archive'),
                ),
                const PopupMenuItem(value: 'delete', child: Text('Delete permanently')),
              ],
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _save,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            child: Text(_editing ? 'Save changes' : 'Create habit'),
          ),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 72,
                  child: TextFormField(
                    controller: _icon,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 24),
                    decoration: const InputDecoration(labelText: 'Icon', counterText: ''),
                    inputFormatters: [_SingleGraphemeFormatter()],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _name,
                    autofocus: !_editing,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Exercise'),
                    validator: (v) {
                      final name = (v ?? '').trim();
                      if (name.isEmpty) return 'Give the habit a name';
                      final dup = data.habits.any(
                        (h) => h.id != widget.habit?.id && h.name.trim().toLowerCase() == name.toLowerCase(),
                      );
                      return dup ? 'A habit with this name already exists' : null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (final e in _emojiSuggestions)
                    InkWell(
                      borderRadius: BorderRadius.circular(22),
                      onTap: () => setState(() => _icon.text = e),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Text(e, style: const TextStyle(fontSize: 22)),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in habitPalette)
                  GestureDetector(
                    onTap: () => setState(() => _color = c),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Color(c),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _color == c ? theme.colorScheme.onSurface : Colors.transparent,
                          width: 3,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            _categoryField(data.categories.map((c) => (c.id, c.name, c.color)).toList()),

            const SectionHeader('What do you record?'),
            if (hasEntries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'The type can’t change once values are logged.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in HabitType.values)
                  ChoiceChip(
                    label: Text(t.label),
                    avatar: Icon(_typeIcon(t), size: 18),
                    selected: _type == t,
                    onSelected: hasEntries
                        ? null
                        : (_) => setState(() {
                            _type = t;
                            _target = null;
                            _targetMax = null;
                            _goalNumber.clear();
                            _goalNumberMax.clear();
                            if (!_supportsGoal) _hasGoal = false;
                          }),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              _typeHelp(_type),
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            if (_type == HabitType.number)
              TextFormField(
                controller: _unit,
                decoration: const InputDecoration(labelText: 'Unit (optional)', hintText: 'cups, pages, km…'),
              ),
            if (_type == HabitType.duration) ...[
              Text('Plain numbers (e.g. in imported sheets) are in', style: theme.textTheme.bodyMedium),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'min', label: Text('Minutes')),
                  ButtonSegment(value: 'h', label: Text('Hours')),
                ],
                selected: {_durationUnit},
                onSelectionChanged: (s) => setState(() => _durationUnit = s.first),
              ),
            ],
            if (_type == HabitType.computed) ...[
              if (timeHabits.length < 2)
                Text(
                  'Create two “Time of day” habits first (e.g. Sleep time and Get up time).',
                  style: TextStyle(color: theme.colorScheme.error),
                )
              else ...[
                DropdownButtonFormField<String>(
                  initialValue: timeHabits.any((h) => h.id == _fromId) ? _fromId : null,
                  decoration: const InputDecoration(labelText: 'From (start time)'),
                  items: [for (final h in timeHabits) DropdownMenuItem(value: h.id, child: Text(h.name))],
                  onChanged: (v) => setState(() => _fromId = v),
                  validator: (v) => v == null ? 'Pick the start time habit' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: timeHabits.any((h) => h.id == _toId) ? _toId : null,
                  decoration: const InputDecoration(labelText: 'To (end time)'),
                  items: [for (final h in timeHabits) DropdownMenuItem(value: h.id, child: Text(h.name))],
                  onChanged: (v) => setState(() => _toId = v),
                  validator: (v) => v == null
                      ? 'Pick the end time habit'
                      : v == _fromId
                      ? 'Pick two different habits'
                      : null,
                ),
              ],
            ],

            const SectionHeader('Goal'),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Tracking only'),
              subtitle: const Text(
                'Only write the value down, like a diary. It is never marked done or missed, so it does not '
                'affect your score or streaks. E.g. movies watched, hours with friends.',
              ),
              value: _trackOnly,
              onChanged: (v) => setState(() => _trackOnly = v),
            ),
            if (!_trackOnly && _supportsGoal) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Set a target'),
                subtitle: Text(_hasGoal ? 'Success when the target is met' : 'Success when any value is logged'),
                value: _hasGoal,
                onChanged: (v) => setState(() => _hasGoal = v),
              ),
              if (_hasGoal) _goalEditor(theme),
            ],

            const SectionHeader('Schedule'),
            SegmentedButton<ScheduleKind>(
              segments: const [
                ButtonSegment(value: ScheduleKind.daily, label: Text('Every day')),
                ButtonSegment(value: ScheduleKind.weekdays, label: Text('Some days')),
                ButtonSegment(value: ScheduleKind.timesPerWeek, label: Text('X / week')),
              ],
              selected: {_scheduleKind},
              onSelectionChanged: (s) => setState(() => _scheduleKind = s.first),
            ),
            const SizedBox(height: 12),
            if (_scheduleKind == ScheduleKind.weekdays)
              Wrap(
                spacing: 6,
                children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(weekdayShort[d - 1]),
                      selected: _days.contains(d),
                      onSelected: (v) => setState(() => v ? _days.add(d) : _days.remove(d)),
                    ),
                ],
              ),
            if (_scheduleKind == ScheduleKind.timesPerWeek)
              Row(
                children: [
                  IconButton.filledTonal(
                    onPressed: _timesPerWeek > 1 ? () => setState(() => _timesPerWeek--) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Expanded(
                    child: Text(
                      '$_timesPerWeek times per week',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton.filledTonal(
                    onPressed: _timesPerWeek < 7 ? () => setState(() => _timesPerWeek++) : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _categoryField(List<(String, String, int)> categories) {
    const newValue = '__new__';
    final valid = categories.any((c) => c.$1 == _categoryId) ? _categoryId : null;
    return DropdownButtonFormField<String?>(
      initialValue: valid,
      key: ValueKey('cat-$valid-${categories.length}'),
      decoration: const InputDecoration(labelText: 'Category'),
      items: [
        const DropdownMenuItem(value: null, child: Text('No category')),
        for (final c in categories)
          DropdownMenuItem(
            value: c.$1,
            child: Row(
              children: [
                CircleAvatar(radius: 6, backgroundColor: Color(c.$3)),
                const SizedBox(width: 10),
                Text(c.$2),
              ],
            ),
          ),
        const DropdownMenuItem(value: newValue, child: Text('+ New category')),
      ],
      onChanged: (v) async {
        if (v == newValue) {
          final created = await showCategoryEditor(context, ref);
          setState(() => _categoryId = created?.id ?? _categoryId);
        } else {
          setState(() => _categoryId = v);
        }
      },
    );
  }

  Widget _goalEditor(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<GoalOperator>(
          segments: [for (final o in GoalOperator.values) ButtonSegment(value: o, label: Text(_operatorLabel(o)))],
          selected: {_operator},
          onSelectionChanged: (s) => setState(() => _operator = s.first),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _targetField(isMax: false)),
            if (_operator == GoalOperator.between) ...[
              const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('and')),
              Expanded(child: _targetField(isMax: true)),
            ],
          ],
        ),
        if (_type == HabitType.time)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Times after midnight (e.g. 00:30) count as late night of the previous day.',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }

  String _operatorLabel(GoalOperator o) {
    if (_type == HabitType.time) {
      return switch (o) {
        GoalOperator.atLeast => 'After',
        GoalOperator.atMost => 'By',
        GoalOperator.equals => 'At',
        GoalOperator.between => 'Between',
      };
    }
    return o.label;
  }

  Widget _targetField({required bool isMax}) {
    final value = isMax ? _targetMax : _target;
    if (_type == HabitType.number) {
      return TextFormField(
        controller: isMax ? _goalNumberMax : _goalNumber,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: isMax ? 'Max' : 'Target', suffixText: _unit.text),
        validator: (v) => double.tryParse((v ?? '').replaceAll(',', '.')) == null ? 'Enter a number' : null,
      );
    }
    final label = value == null
        ? 'Set'
        : _type == HabitType.time
        ? formatClock(value)
        : formatDuration(value);
    return FormField<double>(
      validator: (_) => (isMax ? _targetMax : _target) == null ? 'Required' : null,
      builder: (state) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          side: state.hasError ? BorderSide(color: Theme.of(context).colorScheme.error) : null,
        ),
        onPressed: () async {
          final picked = _type == HabitType.time ? await _pickClock(value) : await _pickDuration(value);
          if (picked != null) {
            setState(() => isMax ? _targetMax = picked : _target = picked);
            state.didChange(picked);
          }
        },
        child: Text(state.hasError ? 'Set a target' : label, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }

  Future<double?> _pickClock(double? current) async {
    final initial = current == null
        ? const TimeOfDay(hour: 22, minute: 30)
        : TimeOfDay(hour: current.round() ~/ 60 % 24, minute: current.round() % 60);
    final t = await showTimePicker(context: context, initialTime: initial);
    return t == null ? null : (t.hour * 60 + t.minute).toDouble();
  }

  Future<double?> _pickDuration(double? current) async {
    final h = TextEditingController(text: current == null ? '' : '${current.round() ~/ 60}');
    final m = TextEditingController(text: current == null ? '' : '${current.round() % 60}');
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Target duration'),
        content: Row(
          children: [
            Expanded(
              child: TextField(
                controller: h,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Hours'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                controller: m,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: const InputDecoration(labelText: 'Minutes'),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () =>
                Navigator.pop(ctx, ((int.tryParse(h.text) ?? 0) * 60 + (int.tryParse(m.text) ?? 0)).toDouble()),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    h.dispose();
    m.dispose();
    return result;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_scheduleKind == ScheduleKind.weekdays && _days.isEmpty) {
      showSnack(context, 'Pick at least one day');
      return;
    }
    if (_type == HabitType.number && _hasGoal && !_trackOnly) {
      _target = double.tryParse(_goalNumber.text.replaceAll(',', '.'));
      _targetMax = double.tryParse(_goalNumberMax.text.replaceAll(',', '.'));
    }
    final useGoal = _hasGoal && !_trackOnly && _supportsGoal && _target != null;
    var target = _target, targetMax = _targetMax;
    if (useGoal &&
        _operator == GoalOperator.between &&
        targetMax != null &&
        targetMax < target! &&
        _type != HabitType.time) {
      (target, targetMax) = (targetMax, target);
    }
    final notifier = ref.read(appDataProvider.notifier);
    final unit = switch (_type) {
      HabitType.number => _unit.text.trim().isEmpty ? null : _unit.text.trim(),
      HabitType.duration => _durationUnit,
      _ => null,
    };
    final schedule = switch (_scheduleKind) {
      ScheduleKind.daily => const Schedule.daily(),
      ScheduleKind.weekdays => Schedule.weekdays(_days.toList()..sort()),
      ScheduleKind.timesPerWeek => Schedule.timesPerWeek(_timesPerWeek),
    };
    final habit = Habit(
      id: widget.habit?.id ?? uuid.v4(),
      name: _name.text.trim(),
      type: _type,
      unit: unit,
      icon: _icon.text.trim().isEmpty ? null : _icon.text.trim(),
      color: _color,
      categoryId: _categoryId,
      goal: useGoal
          ? Goal(operator: _operator, target: target!, targetMax: _operator == GoalOperator.between ? targetMax : null)
          : null,
      schedule: schedule,
      formula: _type == HabitType.computed && _fromId != null && _toId != null
          ? ComputedFormula(fromHabitId: _fromId!, toHabitId: _toId!)
          : null,
      trackOnly: _trackOnly,
      sortOrder: widget.habit?.sortOrder ?? notifier.nextSortOrder,
      archived: widget.habit?.archived ?? false,
      createdAt: widget.habit?.createdAt ?? DateTime.now(),
    );
    await notifier.saveHabit(habit);
    if (mounted) Navigator.pop(context);
  }

  Future<void> _toggleArchive() async {
    final h = widget.habit!;
    await ref.read(appDataProvider.notifier).saveHabit(h.copyWith(archived: !h.archived));
    if (mounted) {
      showSnack(context, h.archived ? '${h.name} restored' : '${h.name} archived');
      Navigator.pop(context);
    }
  }

  Future<void> _delete() async {
    final h = widget.habit!;
    final ok = await confirm(
      context,
      title: 'Delete “${h.name}”?',
      message:
          'All logged values for this habit will be deleted. '
          'Archive it instead if you want to keep its history.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(appDataProvider.notifier).deleteHabit(h.id);
    if (mounted) Navigator.pop(context);
  }
}

IconData _typeIcon(HabitType t) => switch (t) {
  HabitType.boolean => Icons.check_circle_outline,
  HabitType.number => Icons.tag,
  HabitType.duration => Icons.timer_outlined,
  HabitType.time => Icons.schedule,
  HabitType.text => Icons.notes,
  HabitType.computed => Icons.functions,
};

String _typeHelp(HabitType t) => switch (t) {
  HabitType.boolean => 'Did you do it? Tap once to mark done.',
  HabitType.number => 'Count something: cups of tea, pages read, km walked.',
  HabitType.duration => 'How long: phone usage, exercise time, meditation.',
  HabitType.time => 'When it happened: sleep time, wake-up time, work login.',
  HabitType.text => 'Write something down: movie names, a short reflection.',
  HabitType.computed => 'Time between two time-of-day habits, e.g. sleep hours = get up − sleep time.',
};

/// Keeps only the first grapheme (one emoji or letter).
class _SingleGraphemeFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    final chars = newValue.text.characters;
    if (chars.length <= 1) return newValue;
    final last = chars.last;
    return TextEditingValue(
      text: last,
      selection: TextSelection.collapsed(offset: last.length),
    );
  }
}
