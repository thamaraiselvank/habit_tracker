import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../domain/models/entry.dart';
import '../../domain/models/habit.dart';
import '../../domain/utils/dates.dart';
import '../../domain/utils/values.dart';
import 'sheet_reader.dart';

enum MappingKind { ignore, date, existing, create }

/// What to do with one column of the imported sheet.
class ColumnMapping {
  ColumnMapping({
    required this.column,
    required this.header,
    this.kind = MappingKind.ignore,
    this.habitId,
    this.newType = HabitType.number,
    this.newUnit,
    this.note,
  });

  final int column;
  final String header;
  MappingKind kind;

  /// For [MappingKind.existing].
  String? habitId;

  /// For [MappingKind.create].
  HabitType newType;
  String? newUnit;

  /// Why this guess was made (shown in the UI), e.g. "calculated automatically".
  String? note;
}

enum DateOrder { dayFirst, monthFirst }

class ImportResult {
  const ImportResult({
    required this.newHabits,
    required this.entries,
    required this.rowsUsed,
    required this.rowsWithoutDate,
    required this.unreadableCells,
    this.firstDate,
    this.lastDate,
  });

  final List<Habit> newHabits;
  final List<Entry> entries;
  final int rowsUsed;
  final int rowsWithoutDate;
  final int unreadableCells;
  final DateTime? firstDate;
  final DateTime? lastDate;
}

// ------------------------------------------------------------- guessing

/// Guesses a mapping for every column: the date column, matches to existing
/// habits by name, and new habits (with a guessed type) for the rest.
List<ColumnMapping> guessMappings(ParsedSheet sheet, List<Habit> habits) {
  final mappings = <ColumnMapping>[];
  final dateColumn = guessDateColumn(sheet);
  final used = <String>{};
  for (var c = 0; c < sheet.headers.length; c++) {
    final header = sheet.headers[c];
    final m = ColumnMapping(column: c, header: header);
    final samples = sheet.samples(c);
    if (c == dateColumn) {
      m.kind = MappingKind.date;
    } else if (samples.isEmpty) {
      m.kind = MappingKind.ignore;
      m.note = 'Empty column';
    } else {
      final match = matchHabit(header, habits.where((h) => !used.contains(h.id)).toList());
      final (type, unit) = inferType(header, samples);
      m.newType = type;
      m.newUnit = unit;
      if (match != null && match.type == HabitType.computed) {
        m.kind = MappingKind.ignore;
        m.note = 'Calculated automatically by “${match.name}”';
      } else if (match != null) {
        m.kind = MappingKind.existing;
        m.habitId = match.id;
        used.add(match.id);
      } else {
        m.kind = MappingKind.create;
      }
    }
    mappings.add(m);
  }
  return mappings;
}

/// Index of the column that looks like dates, or null.
int? guessDateColumn(ParsedSheet sheet) {
  for (var c = 0; c < sheet.headers.length; c++) {
    final h = normalizeName(sheet.headers[c]);
    if (h == 'date' || h == 'day' || h == 'dates') return c;
  }
  for (var c = 0; c < sheet.headers.length; c++) {
    final samples = sheet.samples(c, 10);
    if (samples.length >= 2 && samples.every((s) => parseDateCell(s, DateOrder.dayFirst) != null && s is! num)) {
      return c;
    }
  }
  return null;
}

/// Finds the habit whose name matches [header] (ignoring case, spaces and
/// punctuation, and tolerating suffixes like "(hr)").
Habit? matchHabit(String header, List<Habit> habits) {
  final n = normalizeName(header);
  if (n.isEmpty) return null;
  for (final h in habits) {
    if (normalizeName(h.name) == n) return h;
  }
  Habit? best;
  var bestLen = 0;
  for (final h in habits) {
    final hn = normalizeName(h.name);
    if (hn.length < 4) continue;
    final shorter = hn.length < n.length ? hn : n;
    final longer = hn.length < n.length ? n : hn;
    // e.g. "Phone Usage" ↔ "Phone Usage (hr)"
    if (longer.startsWith(shorter) && longer.length - shorter.length <= 4 && shorter.length > bestLen) {
      best = h;
      bestLen = shorter.length;
    }
  }
  return best;
}

/// Guesses the habit type (and unit) for a column from its header and values.
(HabitType, String?) inferType(String header, List<Object> samples) {
  final h = header.toLowerCase();
  final strings = samples.map((s) => s.toString().trim()).toList();
  final hasClock = strings.any((s) => RegExp(r'^\d{1,2}:\d{2}').hasMatch(s));
  final timeWords = ['time', 'login', 'logout', 'log in', 'log out', 'wake', 'get up', 'bed', 'start', 'end'];
  final hourWords = ['(hr', 'hour', 'hrs', '(h)'];
  final minuteWords = ['(min', 'minute', 'mins'];

  if (samples.every((s) => s is bool) || strings.every((s) => _boolWords.contains(s.toLowerCase()))) {
    return (HabitType.boolean, null);
  }
  if (hasClock) {
    final looksLikeTime = timeWords.any(h.contains) && !hourWords.any(h.contains);
    return looksLikeTime ? (HabitType.time, null) : (HabitType.duration, 'h');
  }
  final numeric = samples.every((s) => s is num || double.tryParse(s.toString().replaceAll(',', '.')) != null);
  if (numeric) {
    if (hourWords.any(h.contains)) return (HabitType.duration, 'h');
    if (minuteWords.any(h.contains) || h.contains('timing')) return (HabitType.duration, 'min');
    return (HabitType.number, null);
  }
  return (HabitType.text, null);
}

const _boolWords = {'true', 'false', 'yes', 'no', 'y', 'n', 'done', 'not done', '✓', '✗'};

// ------------------------------------------------------------- dates

final _formatsDayFirst = ['yyyy-MM-dd', 'd/M/yyyy', 'd-M-yyyy', 'd.M.yyyy', 'd MMM yyyy', 'd-MMM-yyyy', 'd/M/yy'];
final _formatsMonthFirst = ['yyyy-MM-dd', 'M/d/yyyy', 'M-d-yyyy', 'MMM d, yyyy', 'd MMM yyyy', 'M/d/yy'];

/// Parses a date cell: a DateTime, an Excel serial number or text.
DateTime? parseDateCell(Object? raw, DateOrder order) {
  if (raw == null) return null;
  if (raw is DateTime) return DateTime.utc(raw.year, raw.month, raw.day);
  if (raw is num) {
    if (raw >= 20000 && raw <= 80000) return addDays(DateTime.utc(1899, 12, 30), raw.floor());
    return null;
  }
  final s = raw.toString().trim();
  if (s.isEmpty) return null;
  final iso = DateTime.tryParse(s);
  if (iso != null) return DateTime.utc(iso.year, iso.month, iso.day);
  for (final f in order == DateOrder.dayFirst ? _formatsDayFirst : _formatsMonthFirst) {
    try {
      final d = DateFormat(f, 'en_US').parseStrict(s);
      if (d.year >= 1990 && d.year <= 2100) return DateTime.utc(d.year, d.month, d.day);
    } on FormatException {
      continue;
    }
  }
  return null;
}

// ------------------------------------------------------------- building

/// Turns the sheet and mappings into habits to create and entries to write.
///
/// Dates come from the column mapped as [MappingKind.date]; when there is
/// none, rows are treated as consecutive days starting at [startDate].
ImportResult buildImport({
  required ParsedSheet sheet,
  required List<ColumnMapping> mappings,
  required List<Habit> existing,
  DateTime? startDate,
  DateOrder dateOrder = DateOrder.dayFirst,
  int firstSortOrder = 0,
  DateTime? now,
}) {
  const uuid = Uuid();
  final created = now ?? DateTime.now();
  final dateMapping = mappings.where((m) => m.kind == MappingKind.date).firstOrNull;
  if (dateMapping == null && startDate == null) {
    throw ArgumentError('Need a date column or a start date');
  }

  // Resolve target habits.
  final byId = {for (final h in existing) h.id: h};
  final targets = <int, Habit>{};
  final newHabits = <Habit>[];
  var order = firstSortOrder;
  for (final m in mappings) {
    if (m.kind == MappingKind.existing && m.habitId != null && byId[m.habitId] != null) {
      final h = byId[m.habitId]!;
      if (h.type != HabitType.computed) targets[m.column] = h;
    } else if (m.kind == MappingKind.create && m.newType != HabitType.computed) {
      final name = m.header.trim().isEmpty ? 'Column ${m.column + 1}' : m.header.trim();
      final h = Habit(
        id: uuid.v4(),
        name: name,
        type: m.newType,
        unit: m.newType == HabitType.duration ? (m.newUnit ?? 'min') : m.newUnit,
        trackOnly: m.newType != HabitType.boolean,
        sortOrder: order++,
        createdAt: created,
      );
      newHabits.add(h);
      targets[m.column] = h;
    }
  }

  final entries = <String, Entry>{};
  var rowsUsed = 0, noDate = 0, unreadable = 0;
  DateTime? first, last;
  for (var r = 0; r < sheet.rows.length; r++) {
    final day = dateMapping != null
        ? parseDateCell(sheet.cell(r, dateMapping.column), dateOrder)
        : addDays(dayOf(startDate!), r);
    if (day == null) {
      noDate++;
      continue;
    }
    var any = false;
    for (final t in targets.entries) {
      final raw = sheet.cell(r, t.key);
      if (raw == null || (raw is String && raw.trim().isEmpty)) continue;
      final value = parseValue(
        t.value.type,
        raw is DateTime ? DateFormat('H:mm').format(raw) : raw,
        unit: t.value.unit,
      );
      if (value == null) {
        unreadable++;
        continue;
      }
      final key = dateKey(day);
      entries['${t.value.id}|$key'] = Entry(habitId: t.value.id, date: key, value: value, updatedAt: created);
      any = true;
    }
    if (any) {
      rowsUsed++;
      if (first == null || day.isBefore(first)) first = day;
      if (last == null || day.isAfter(last)) last = day;
    }
  }

  // New habits only keep the ones that received data.
  final withData = {for (final e in entries.values) e.habitId};
  return ImportResult(
    newHabits: newHabits.where((h) => withData.contains(h.id)).toList(),
    entries: entries.values.toList(),
    rowsUsed: rowsUsed,
    rowsWithoutDate: noDate,
    unreadableCells: unreadable,
    firstDate: first,
    lastDate: last,
  );
}
