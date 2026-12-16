import 'dart:typed_data';

import 'package:excel/excel.dart' as xl;

import '../domain/models/habit.dart';
import '../domain/stats/stats_engine.dart';
import '../domain/utils/dates.dart';
import 'table_export.dart';

/// Builds an .xlsx workbook with two sheets:
/// "Entries" (one row per day, like the original sheet) and
/// "Summary" (consistency, streaks and averages per habit for [range]).
Uint8List buildWorkbook(StatsEngine engine, List<Habit> habits, DateRange range) {
  final book = xl.Excel.createExcel();
  final defaultSheet = book.getDefaultSheet() ?? 'Sheet1';

  _write(book['Entries'], buildWideTable(engine, habits, range), firstColumnWidth: 12);
  final summary = buildSummaryTable(engine, habits.where((h) => !h.archived).toList(), range);
  summary.insert(0, ['Period', '${dateKey(range.start)} to ${dateKey(range.end)}']);
  summary.insert(1, ['Overall score %', _pct(engine.overallScore(range))]);
  summary.insert(2, []);
  _write(book['Summary'], summary, headerRow: 3, firstColumnWidth: 24);

  book.setDefaultSheet('Entries');
  if (defaultSheet != 'Entries' && defaultSheet != 'Summary') book.delete(defaultSheet);
  final bytes = book.encode();
  if (bytes == null) throw StateError('Could not create the Excel file');
  return Uint8List.fromList(bytes);
}

int? _pct(double? v) => v == null ? null : (v * 100).round();

void _write(xl.Sheet sheet, List<List<Object?>> rows, {int headerRow = 0, double firstColumnWidth = 14}) {
  for (final row in rows) {
    sheet.appendRow([for (final v in row) _cell(v)]);
  }
  if (rows.length > headerRow) {
    final style = xl.CellStyle(bold: true, backgroundColorHex: xl.ExcelColor.fromHexString('#E8F1EE'));
    for (var c = 0; c < rows[headerRow].length; c++) {
      sheet.cell(xl.CellIndex.indexByColumnRow(columnIndex: c, rowIndex: headerRow)).cellStyle = style;
    }
  }
  sheet.setColumnWidth(0, firstColumnWidth);
}

xl.CellValue? _cell(Object? v) => switch (v) {
  null => null,
  'TRUE' => const xl.BoolCellValue(true),
  'FALSE' => const xl.BoolCellValue(false),
  final int i => xl.IntCellValue(i),
  final double d => xl.DoubleCellValue(d),
  final bool b => xl.BoolCellValue(b),
  _ => xl.TextCellValue(v.toString()),
};
