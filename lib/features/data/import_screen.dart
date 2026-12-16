import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/import/import_plan.dart';
import '../../data/import/sheet_reader.dart';
import '../../domain/models/habit.dart';
import '../../domain/utils/dates.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import 'file_io.dart';

/// Import an Excel (.xlsx) or CSV file: map each column to a habit,
/// preview, then import.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  String? _fileName;
  List<ParsedSheet> _sheets = [];
  int _sheetIndex = 0;
  List<ColumnMapping> _mappings = [];
  DateOrder _dateOrder = DateOrder.dayFirst;
  DateTime? _startDate;
  bool _busy = false;

  ParsedSheet? get _sheet => _sheets.isEmpty ? null : _sheets[_sheetIndex];

  bool get _hasDateColumn => _mappings.any((m) => m.kind == MappingKind.date);

  Future<void> _pick() async {
    setState(() => _busy = true);
    try {
      final picked = await pickFile(extensions: ['xlsx', 'csv']);
      if (picked == null) return;
      final sheets = readSheets(picked.$1, picked.$2);
      if (sheets.isEmpty) throw const FormatException('No table found in this file.');
      setState(() {
        _fileName = picked.$1;
        _sheets = sheets;
        _sheetIndex = 0;
      });
      _guess();
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Could not read the file: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _guess() {
    final sheet = _sheet!;
    final habits = ref.read(appDataProvider).habits;
    final today = ref.read(todayProvider);
    setState(() {
      _mappings = guessMappings(sheet, habits);
      // Without dates, assume the last row is today.
      _startDate = addDays(today, -(sheet.rows.length - 1));
    });
  }

  ImportResult? _preview() {
    final sheet = _sheet;
    if (sheet == null) return null;
    try {
      return buildImport(
        sheet: sheet,
        mappings: _mappings,
        existing: ref.read(appDataProvider).habits,
        startDate: _hasDateColumn ? null : _startDate,
        dateOrder: _dateOrder,
        firstSortOrder: ref.read(appDataProvider.notifier).nextSortOrder,
      );
    } on ArgumentError {
      return null;
    }
  }

  Future<void> _import(ImportResult result) async {
    final existingCount = result.entries.where((e) {
      return ref.read(appDataProvider).entries[e.habitId]?.containsKey(e.date) ?? false;
    }).length;
    final ok = await confirm(
      context,
      title: 'Import ${result.entries.length} values?',
      message: [
        'Days: ${result.rowsUsed}'
            '${result.firstDate == null ? '' : ' (${_fmt(result.firstDate!)} – ${_fmt(result.lastDate!)})'}',
        if (result.newHabits.isNotEmpty) 'New habits: ${result.newHabits.map((h) => h.name).join(', ')}',
        if (existingCount > 0) '$existingCount existing values will be overwritten.',
      ].join('\n\n'),
      confirmLabel: 'Import',
    );
    if (!ok) return;
    setState(() => _busy = true);
    try {
      await ref.read(appDataProvider.notifier).importData(newHabits: result.newHabits, entries: result.entries);
      if (!mounted) return;
      showSnack(context, 'Imported ${result.entries.length} values');
      Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _fmt(DateTime d) => DateFormat('d MMM yyyy').format(d);

  @override
  Widget build(BuildContext context) {
    final sheet = _sheet;
    final result = _preview();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Import Excel / CSV')),
      bottomNavigationBar: sheet == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (result != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(
                          '${result.entries.length} values over ${result.rowsUsed} days'
                          '${result.newHabits.isEmpty ? '' : ' · ${result.newHabits.length} new habits'}'
                          '${result.rowsWithoutDate > 0 ? ' · ${result.rowsWithoutDate} rows without a date skipped' : ''}'
                          '${result.unreadableCells > 0 ? ' · ${result.unreadableCells} cells unreadable' : ''}',
                          style: theme.textTheme.bodySmall,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    FilledButton.icon(
                      onPressed: _busy || result == null || result.entries.isEmpty ? null : () => _import(result),
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                      icon: const Icon(Icons.download_done),
                      label: const Text('Import'),
                    ),
                  ],
                ),
              ),
            ),
      body: sheet == null
          ? EmptyState(
              icon: Icons.upload_file,
              title: 'Bring in your Excel sheet',
              message:
                  'Pick a .xlsx or .csv file with one row per day and one column per habit. '
                  'You can match each column to a habit before anything is imported.',
              action: FilledButton.icon(
                onPressed: _busy ? null : _pick,
                icon: const Icon(Icons.folder_open),
                label: const Text('Choose file'),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              children: [
                if (_busy) const LinearProgressIndicator(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.description_outlined),
                  title: Text(_fileName ?? ''),
                  subtitle: Text('${sheet.rows.length} rows · ${sheet.headers.length} columns'),
                  trailing: TextButton(onPressed: _pick, child: const Text('Change')),
                ),
                if (_sheets.length > 1)
                  DropdownButtonFormField<int>(
                    initialValue: _sheetIndex,
                    decoration: const InputDecoration(labelText: 'Sheet'),
                    items: [
                      for (var i = 0; i < _sheets.length; i++) DropdownMenuItem(value: i, child: Text(_sheets[i].name)),
                    ],
                    onChanged: (i) {
                      if (i == null) return;
                      setState(() => _sheetIndex = i);
                      _guess();
                    },
                  ),
                const SectionHeader('Dates'),
                _dateCard(theme),
                const SectionHeader('Columns'),
                Text(
                  'Check where each column goes. Matching habits were picked by name.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                for (final m in _mappings) _MappingCard(mapping: m, sheet: sheet, onChanged: () => setState(() {})),
              ],
            ),
    );
  }

  Widget _dateCard(ThemeData theme) {
    if (_hasDateColumn) {
      final m = _mappings.firstWhere((m) => m.kind == MappingKind.date);
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Dates are read from the “${m.header}” column.'),
              const SizedBox(height: 8),
              SegmentedButton<DateOrder>(
                segments: const [
                  ButtonSegment(value: DateOrder.dayFirst, label: Text('DD/MM/YYYY')),
                  ButtonSegment(value: DateOrder.monthFirst, label: Text('MM/DD/YYYY')),
                ],
                selected: {_dateOrder},
                onSelectionChanged: (s) => setState(() => _dateOrder = s.first),
              ),
            ],
          ),
        ),
      );
    }
    final DateTime today = ref.read(todayProvider);
    final DateTime start = _startDate ?? today;
    final end = addDays(start, (_sheet?.rows.length ?? 1) - 1);
    return Card(
      child: ListTile(
        leading: const Icon(Icons.event),
        title: Text('No date column — rows are consecutive days from ${_fmt(start)}'),
        subtitle: Text('Last row = ${_fmt(end)}. Tap to change the first day.'),
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: DateTime(start.year, start.month, start.day),
            firstDate: DateTime(2000),
            lastDate: DateTime(2100),
          );
          if (picked != null) setState(() => _startDate = dayOf(picked));
        },
      ),
    );
  }
}

class _MappingCard extends ConsumerWidget {
  const _MappingCard({required this.mapping, required this.sheet, required this.onChanged});

  final ColumnMapping mapping;
  final ParsedSheet sheet;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final habits = ref.watch(appDataProvider).habits.where((h) => h.type != HabitType.computed).toList();
    final samples = sheet.samples(mapping.column, 4).map(_show).join(' · ');
    final value = switch (mapping.kind) {
      MappingKind.ignore => 'ignore',
      MappingKind.date => 'date',
      MappingKind.create => 'new',
      MappingKind.existing => 'habit:${mapping.habitId}',
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(mapping.header, style: theme.textTheme.titleSmall),
              if (samples.isNotEmpty)
                Text(
                  'e.g. $samples',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              if (mapping.note != null)
                Text(mapping.note!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.tertiary)),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: value,
                isExpanded: true,
                decoration: const InputDecoration(isDense: true, labelText: 'Import into'),
                items: [
                  const DropdownMenuItem(value: 'ignore', child: Text("Don't import")),
                  const DropdownMenuItem(value: 'date', child: Text('📅 Date of the row')),
                  const DropdownMenuItem(value: 'new', child: Text('➕ New habit')),
                  for (final h in habits)
                    DropdownMenuItem(
                      value: 'habit:${h.id}',
                      child: Text('${h.icon ?? ''} ${h.name}'.trim(), overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  if (v == 'date') {
                    // Only one date column.
                    for (final m in _siblings(context)) {
                      if (m.kind == MappingKind.date) m.kind = MappingKind.ignore;
                    }
                  }
                  mapping.kind = switch (v) {
                    'ignore' => MappingKind.ignore,
                    'date' => MappingKind.date,
                    'new' => MappingKind.create,
                    _ => MappingKind.existing,
                  };
                  mapping.habitId = v.startsWith('habit:') ? v.substring(6) : null;
                  onChanged();
                },
              ),
              if (mapping.kind == MappingKind.create) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<HabitType>(
                        initialValue: mapping.newType,
                        isDense: true,
                        decoration: const InputDecoration(isDense: true, labelText: 'Type'),
                        items: [
                          for (final t in HabitType.values.where((t) => t != HabitType.computed))
                            DropdownMenuItem(value: t, child: Text(t.label)),
                        ],
                        onChanged: (t) {
                          if (t == null) return;
                          mapping.newType = t;
                          mapping.newUnit = t == HabitType.duration ? (mapping.newUnit ?? 'min') : null;
                          onChanged();
                        },
                      ),
                    ),
                    if (mapping.newType == HabitType.duration) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: mapping.newUnit == 'h' ? 'h' : 'min',
                          decoration: const InputDecoration(isDense: true, labelText: 'Numbers are in'),
                          items: const [
                            DropdownMenuItem(value: 'min', child: Text('Minutes')),
                            DropdownMenuItem(value: 'h', child: Text('Hours')),
                          ],
                          onChanged: (u) {
                            mapping.newUnit = u;
                            onChanged();
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  mapping.newType == HabitType.boolean
                      ? 'Created as a yes/no habit. You can edit it later.'
                      : 'Created as “tracking only”. Add a goal later to include it in insights.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<ColumnMapping> _siblings(BuildContext context) =>
      context.findAncestorStateOfType<_ImportScreenState>()?._mappings ?? const [];

  static String _show(Object v) {
    if (v is DateTime) return DateFormat('d MMM yyyy').format(v);
    if (v is double && v == v.roundToDouble()) return v.toInt().toString();
    return v.toString();
  }
}
