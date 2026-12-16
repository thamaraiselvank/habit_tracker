import 'dart:convert';

import 'package:excel/excel.dart' as xl;
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_tracker/data/excel_export.dart';
import 'package:habit_tracker/data/import/import_plan.dart';
import 'package:habit_tracker/data/import/sheet_reader.dart';
import 'package:habit_tracker/data/table_export.dart';
import 'package:habit_tracker/domain/models/entry.dart';
import 'package:habit_tracker/domain/models/habit.dart';
import 'package:habit_tracker/domain/stats/stats_engine.dart';
import 'package:habit_tracker/domain/templates/default_template.dart';
import 'package:habit_tracker/domain/utils/dates.dart';

/// The header and a sample row from the user's original Excel sheet.
const originalCsv =
    'Sleep Time,Get up Time,Sleep Hours,No Phone Before 9AM,Exercise,Breathing Exercise,Exercise Timing,'
    'Meditation,Walking,Reading Book,Skin Care(M),Skin Care(N),Brushing Night,No phone After 10PM,'
    'Phone Usage (hr),Tea,With Friends (hr),Login (Work),Logout (Work),Working Hours,Actual Working Hours,'
    'Movies count,Movies Name\n'
    '0:00:00,7:30,7.50,TRUE,TRUE,TRUE,20.00,2.00,5,6,TRUE,FALSE,TRUE,TRUE,5:05:00,3,2,,,,,,\n'
    '23:30:00,7:00,7.50,FALSE,FALSE,TRUE,0,5,3,10,TRUE,TRUE,TRUE,FALSE,3:10:00,2,0,9:30,18:45,9.25,8,1,Inception\n';

void main() {
  group('original Excel sheet (CSV, no date column)', () {
    final template = buildDefaultTemplate(now: DateTime(2026, 12, 1));
    final sheet = readSheets('habits.csv', utf8.encode(originalCsv)).single;

    test('maps every column to the starter habits', () {
      final mappings = guessMappings(sheet, template.habits);
      expect(guessDateColumn(sheet), isNull);
      String? target(String header) {
        final m = mappings.firstWhere((m) => m.header == header);
        return m.kind == MappingKind.existing ? template.habits.firstWhere((h) => h.id == m.habitId).name : null;
      }

      expect(target('Sleep Time'), 'Sleep Time');
      expect(target('Skin Care(M)'), 'Skin Care (M)');
      expect(target('Skin Care(N)'), 'Skin Care (N)');
      expect(target('Phone Usage (hr)'), 'Phone Usage');
      expect(target('With Friends (hr)'), 'With Friends');
      expect(target('No phone After 10PM'), 'No Phone After 10PM');
      expect(target('Movies Name'), 'Movies Name');
      // Calculated columns are ignored.
      expect(mappings.firstWhere((m) => m.header == 'Sleep Hours').kind, MappingKind.ignore);
      expect(mappings.firstWhere((m) => m.header == 'Working Hours').kind, MappingKind.ignore);
      expect(mappings.where((m) => m.kind == MappingKind.create), isEmpty);
    });

    test('builds entries for consecutive days', () {
      final mappings = guessMappings(sheet, template.habits);
      final result = buildImport(
        sheet: sheet,
        mappings: mappings,
        existing: template.habits,
        startDate: DateTime.utc(2026, 12, 1),
      );
      expect(result.newHabits, isEmpty);
      expect(result.rowsUsed, 2);
      expect(result.unreadableCells, 0);

      Object? value(String habit, String date) {
        final id = template.habits.firstWhere((h) => h.name == habit).id;
        return result.entries.where((e) => e.habitId == id && e.date == date).firstOrNull?.value;
      }

      expect(value('Sleep Time', '2026-12-01'), 0);
      expect(value('Get up Time', '2026-12-01'), 450);
      expect(value('Phone Usage', '2026-12-01'), 305);
      expect(value('With Friends', '2026-12-01'), 120); // hours → minutes
      expect(value('Exercise Timing', '2026-12-01'), 20);
      expect(value('Skin Care (N)', '2026-12-01'), false);
      expect(value('Movies Name', '2026-12-02'), 'Inception');
      expect(value('Logout (Work)', '2026-12-02'), 18 * 60 + 45);

      // Sleep hours are calculated from the imported times.
      final entries = <String, Map<String, Entry>>{};
      for (final e in result.entries) {
        (entries[e.habitId] ??= {})[e.date] = e;
      }
      final engine = StatsEngine(habits: template.habits, entriesByHabit: entries, today: DateTime.utc(2026, 12, 2));
      final sleepHours = template.habits.firstWhere((h) => h.name == 'Sleep Hours');
      expect(engine.valueOn(sleepHours, '2026-12-01'), 450);
    });
  });

  test('new habits are created with guessed types', () {
    const csv =
        'Date,Water (glasses),Gym,Bed time,Journal\n'
        '2026-12-01,8,yes,22:45,Felt good\n'
        '02/12/2026,6,no,23:10,\n';
    final sheet = readSheets('x.csv', utf8.encode(csv)).single;
    final mappings = guessMappings(sheet, const []);
    expect(mappings[0].kind, MappingKind.date);
    expect(mappings[1].newType, HabitType.number);
    expect(mappings[2].newType, HabitType.boolean);
    expect(mappings[3].newType, HabitType.time);
    expect(mappings[4].newType, HabitType.text);
    final result = buildImport(sheet: sheet, mappings: mappings, existing: const []);
    expect(result.newHabits.length, 4);
    expect(result.firstDate, DateTime.utc(2026, 12, 1));
    expect(result.lastDate, DateTime.utc(2026, 12, 2), reason: 'day-first date order');
    expect(result.entries.length, 7);
  });

  test('Excel export reads back through the importer', () {
    final t = buildDefaultTemplate(now: DateTime(2026, 12, 1));
    Habit h(String name) => t.habits.firstWhere((x) => x.name == name);
    Entry e(String name, String date, Object value) =>
        Entry(habitId: h(name).id, date: date, value: value, updatedAt: DateTime(2026));
    final entries = <String, Map<String, Entry>>{};
    for (final x in [
      e('Exercise', '2026-12-01', true),
      e('Phone Usage', '2026-12-01', 185.0),
      e('Sleep Time', '2026-12-01', 1410.0),
      e('Tea', '2026-12-02', 2.0),
      e('Movies Name', '2026-12-02', 'Dune'),
    ]) {
      (entries[x.habitId] ??= {})[x.date] = x;
    }
    final engine = StatsEngine(habits: t.habits, entriesByHabit: entries, today: DateTime.utc(2026, 12, 2));
    final range = dataRange(engine, DateTime.utc(2026, 12, 2))!;
    final bytes = buildWorkbook(engine, t.habits, range);

    final book = xl.Excel.decodeBytes(bytes);
    expect(book.tables.keys, containsAll(['Entries', 'Summary']));

    final sheets = readSheets('export.xlsx', bytes);
    final entriesSheet = sheets.firstWhere((s) => s.name == 'Entries');
    final mappings = guessMappings(entriesSheet, t.habits);
    final result = buildImport(sheet: entriesSheet, mappings: mappings, existing: t.habits);
    expect(result.newHabits, isEmpty);
    expect(result.unreadableCells, 0);
    final byKey = {for (final x in result.entries) '${x.habitId}|${x.date}': x.value};
    expect(byKey['${h('Exercise').id}|2026-12-01'], true);
    expect(byKey['${h('Phone Usage').id}|2026-12-01'], 185);
    expect(byKey['${h('Sleep Time').id}|2026-12-01'], 1410);
    expect(byKey['${h('Tea').id}|2026-12-02'], 2);
    expect(byKey['${h('Movies Name').id}|2026-12-02'], 'Dune');
  });

  test('date parsing', () {
    expect(parseDateCell('2026-12-05', DateOrder.dayFirst), DateTime.utc(2026, 12, 5));
    expect(parseDateCell('05/12/2026', DateOrder.dayFirst), DateTime.utc(2026, 12, 5));
    expect(parseDateCell('12/05/2026', DateOrder.monthFirst), DateTime.utc(2026, 12, 5));
    expect(parseDateCell(46361, DateOrder.dayFirst), DateTime.utc(2026, 12, 5)); // Excel serial
    expect(parseDateCell('5 Dec 2026', DateOrder.dayFirst), DateTime.utc(2026, 12, 5));
    expect(parseDateCell('hello', DateOrder.dayFirst), isNull);
    expect(dateKey(parseDateCell(DateTime(2026, 12, 5, 13), DateOrder.dayFirst)!), '2026-12-05');
  });
}
