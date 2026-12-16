import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../domain/models/category.dart';
import '../domain/models/entry.dart';
import '../domain/models/habit.dart';
import 'backup.dart';

/// SQLite storage for habits, categories, entries and day notes.
///
/// Schema changes: bump [schemaVersion] and add a step to [_migrate].
/// Never drop user data.
class AppDatabase {
  AppDatabase._(this._db);

  static const schemaVersion = 1;
  final Database _db;

  static Future<AppDatabase> open({String? path, DatabaseFactory? factory}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), 'habit_tracker.db');
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, version) => _migrate(db, 0, version),
        onUpgrade: _migrate,
      ),
    );
    return AppDatabase._(db);
  }

  static Future<void> _migrate(Database db, int from, int to) async {
    if (from < 1) {
      await db.execute('''
        CREATE TABLE categories (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          color INTEGER NOT NULL,
          sort_order INTEGER NOT NULL DEFAULT 0
        )''');
      await db.execute('''
        CREATE TABLE habits (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          type TEXT NOT NULL,
          unit TEXT,
          icon TEXT,
          color INTEGER,
          category_id TEXT,
          goal TEXT,
          schedule TEXT NOT NULL,
          formula TEXT,
          track_only INTEGER NOT NULL DEFAULT 0,
          sort_order INTEGER NOT NULL DEFAULT 0,
          archived INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL
        )''');
      await db.execute('''
        CREATE TABLE entries (
          habit_id TEXT NOT NULL REFERENCES habits(id) ON DELETE CASCADE,
          date TEXT NOT NULL,
          bool_value INTEGER,
          num_value REAL,
          text_value TEXT,
          skipped INTEGER NOT NULL DEFAULT 0,
          note TEXT,
          updated_at TEXT NOT NULL,
          PRIMARY KEY (habit_id, date)
        )''');
      await db.execute('CREATE INDEX idx_entries_date ON entries(date)');
      await db.execute('''
        CREATE TABLE day_notes (
          date TEXT PRIMARY KEY,
          mood INTEGER,
          note TEXT
        )''');
    }
  }

  Future<void> close() => _db.close();

  // ------------------------------------------------------------- reads

  Future<List<Habit>> habits() async => (await _db.query('habits', orderBy: 'sort_order')).map(Habit.fromRow).toList();

  Future<List<Category>> categories() async =>
      (await _db.query('categories', orderBy: 'sort_order')).map(Category.fromRow).toList();

  Future<List<Entry>> entries() async => (await _db.query('entries')).map(Entry.fromRow).toList();

  Future<List<DayNote>> dayNotes() async => (await _db.query('day_notes')).map(DayNote.fromRow).toList();

  // ------------------------------------------------------------- writes

  Future<void> upsertHabits(List<Habit> habits) async {
    final batch = _db.batch();
    for (final h in habits) {
      batch.insert('habits', h.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> deleteHabit(String id) => _db.delete('habits', where: 'id = ?', whereArgs: [id]);

  Future<void> upsertCategories(List<Category> categories) async {
    final batch = _db.batch();
    for (final c in categories) {
      batch.insert('categories', c.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> deleteCategory(String id) async {
    await _db.transaction((txn) async {
      await txn.update('habits', {'category_id': null}, where: 'category_id = ?', whereArgs: [id]);
      await txn.delete('categories', where: 'id = ?', whereArgs: [id]);
    });
  }

  Future<void> upsertEntries(List<Entry> entries) async {
    final batch = _db.batch();
    for (final e in entries) {
      batch.insert('entries', e.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
  }

  Future<void> deleteEntry(String habitId, String date) =>
      _db.delete('entries', where: 'habit_id = ? AND date = ?', whereArgs: [habitId, date]);

  Future<void> upsertDayNote(DayNote note) async {
    if (note.isEmpty) {
      await _db.delete('day_notes', where: 'date = ?', whereArgs: [note.date]);
    } else {
      await _db.insert('day_notes', note.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  /// Deletes everything.
  Future<void> clearAll() async {
    await _db.transaction((txn) async {
      await txn.delete('entries');
      await txn.delete('day_notes');
      await txn.delete('habits');
      await txn.delete('categories');
    });
  }

  /// Replaces all data with a backup, in one transaction.
  Future<void> restore(BackupSnapshot s) async {
    await _db.transaction((txn) async {
      await txn.delete('entries');
      await txn.delete('day_notes');
      await txn.delete('habits');
      await txn.delete('categories');
      final batch = txn.batch();
      for (final c in s.categories) {
        batch.insert('categories', c.toRow());
      }
      for (final h in s.habits) {
        batch.insert('habits', h.toRow());
      }
      final habitIds = {for (final h in s.habits) h.id};
      for (final e in s.entries) {
        if (habitIds.contains(e.habitId)) {
          batch.insert('entries', e.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      for (final n in s.dayNotes) {
        batch.insert('day_notes', n.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
    });
  }
}
