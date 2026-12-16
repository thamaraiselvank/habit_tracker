import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart' as xl;

/// A table read from a CSV or Excel file: a header row and data rows.
/// Cell values are `String`, `num`, `bool` or `DateTime` (or null).
class ParsedSheet {
  ParsedSheet({required this.name, required this.headers, required this.rows});

  final String name;
  final List<String> headers;
  final List<List<Object?>> rows;

  Object? cell(int row, int column) {
    final r = rows[row];
    return column < r.length ? r[column] : null;
  }

  /// Up to [n] non-empty values from a column, for previews and type guessing.
  List<Object> samples(int column, [int n = 30]) {
    final out = <Object>[];
    for (var r = 0; r < rows.length && out.length < n; r++) {
      final v = cell(r, column);
      if (v == null || (v is String && v.trim().isEmpty)) continue;
      out.add(v);
    }
    return out;
  }
}

/// Reads every non-empty sheet of an .xlsx file, or the single table of a
/// .csv file. Throws [FormatException] when the file can't be read.
List<ParsedSheet> readSheets(String fileName, List<int> bytes) {
  final lower = fileName.toLowerCase();
  if (lower.endsWith('.csv') || lower.endsWith('.txt')) {
    final text = utf8.decode(bytes, allowMalformed: true).replaceFirst('﻿', '');
    final rows = Csv().decode(text);
    final sheet = _toSheet('CSV', rows);
    return sheet == null ? [] : [sheet];
  }
  if (lower.endsWith('.xlsx')) {
    final xl.Excel book;
    try {
      book = xl.Excel.decodeBytes(bytes);
    } catch (_) {
      throw const FormatException('Could not read this Excel file. Save it as .xlsx or .csv and try again.');
    }
    final sheets = <ParsedSheet>[];
    for (final entry in book.tables.entries) {
      final rows = [
        for (final row in entry.value.rows) [for (final cell in row) _cellValue(cell?.value)],
      ];
      final sheet = _toSheet(entry.key, rows);
      if (sheet != null) sheets.add(sheet);
    }
    return sheets;
  }
  throw const FormatException('Pick a .xlsx or .csv file (old .xls files must be re-saved as .xlsx).');
}

ParsedSheet? _toSheet(String name, List<List<dynamic>> raw) {
  final rows = [
    for (final r in raw) [for (final c in r) c is String && c.trim().isEmpty ? null : c as Object?],
  ];
  final headerIndex = rows.indexWhere((r) => r.where((c) => c != null).length >= 2);
  if (headerIndex < 0) return null;
  final header = rows[headerIndex];
  final width = rows.fold<int>(0, (m, r) => r.length > m ? r.length : m);
  final headers = [
    for (var i = 0; i < width; i++)
      i < header.length && header[i] != null ? header[i].toString().trim() : 'Column ${i + 1}',
  ];
  final data = rows.skip(headerIndex + 1).where((r) => r.any((c) => c != null)).toList();
  return ParsedSheet(name: name, headers: headers, rows: data);
}

Object? _cellValue(xl.CellValue? v) => switch (v) {
  null => null,
  xl.TextCellValue() => v.value.toString(),
  xl.IntCellValue() => v.value,
  xl.DoubleCellValue() => v.value,
  xl.BoolCellValue() => v.value,
  xl.DateCellValue() => DateTime.utc(v.year, v.month, v.day),
  xl.DateTimeCellValue() => DateTime.utc(v.year, v.month, v.day, v.hour, v.minute, v.second),
  xl.TimeCellValue() => '${v.hour}:${v.minute.toString().padLeft(2, '0')}:${v.second.toString().padLeft(2, '0')}',
  xl.FormulaCellValue() => null,
};
