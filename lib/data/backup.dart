import 'dart:convert';

import '../domain/models/category.dart';
import '../domain/models/entry.dart';
import '../domain/models/habit.dart';

/// A full copy of the user's data, used for JSON backup and restore.
class BackupSnapshot {
  const BackupSnapshot({
    required this.habits,
    required this.categories,
    required this.entries,
    required this.dayNotes,
    this.settings = const {},
    this.exportedAt,
  });

  static const formatVersion = 1;
  static const appId = 'habit_tracker';

  final List<Habit> habits;
  final List<Category> categories;
  final List<Entry> entries;
  final List<DayNote> dayNotes;
  final Map<String, Object?> settings;
  final DateTime? exportedAt;

  Map<String, Object?> toJson() => {
    'app': appId,
    'formatVersion': formatVersion,
    'exportedAt': (exportedAt ?? DateTime.now()).toIso8601String(),
    'settings': settings,
    'categories': categories.map((c) => c.toJson()).toList(),
    'habits': habits.map((h) => h.toJson()).toList(),
    'entries': entries.map((e) => e.toJson()).toList(),
    'dayNotes': dayNotes.map((n) => n.toJson()).toList(),
  };

  String encode() => const JsonEncoder.withIndent(' ').convert(toJson());

  /// Throws [FormatException] when [source] is not a backup from this app.
  factory BackupSnapshot.decode(String source) {
    final Object? json;
    try {
      json = jsonDecode(source);
    } on FormatException {
      throw const FormatException('This file is not valid JSON.');
    }
    if (json is! Map || json['app'] != appId) {
      throw const FormatException('This file is not a Habit Tracker backup.');
    }
    final Map data = json;
    final version = (data['formatVersion'] as num?)?.toInt() ?? 0;
    if (version > formatVersion) {
      throw const FormatException('This backup was made by a newer version of the app.');
    }
    List<Map<String, Object?>> list(String key) =>
        ((data[key] as List?) ?? const []).map((e) => (e as Map).cast<String, Object?>()).toList();
    return BackupSnapshot(
      categories: list('categories').map(Category.fromJson).toList(),
      habits: list('habits').map(Habit.fromJson).toList(),
      entries: list('entries').map(Entry.fromJson).toList(),
      dayNotes: list('dayNotes').map(DayNote.fromJson).toList(),
      settings: ((data['settings'] as Map?) ?? const {}).cast<String, Object?>(),
      exportedAt: DateTime.tryParse(data['exportedAt'] as String? ?? ''),
    );
  }
}
