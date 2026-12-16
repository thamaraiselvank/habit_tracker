import 'package:flutter_test/flutter_test.dart';
import 'package:habit_tracker/data/app_database.dart';
import 'package:habit_tracker/data/backup.dart';
import 'package:habit_tracker/domain/models/category.dart';
import 'package:habit_tracker/domain/models/entry.dart';
import 'package:habit_tracker/domain/templates/default_template.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppDatabase db;

  setUp(() async {
    db = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
  });

  tearDown(() => db.close());

  test('habits, entries and notes round-trip through SQLite and JSON backup', () async {
    final t = buildDefaultTemplate();
    await db.upsertCategories(t.categories);
    await db.upsertHabits(t.habits);
    final exercise = t.habits.firstWhere((h) => h.name == 'Exercise');
    final phone = t.habits.firstWhere((h) => h.name == 'Phone Usage');
    final movies = t.habits.firstWhere((h) => h.name == 'Movies Name');
    final now = DateTime(2026, 12, 16);
    await db.upsertEntries([
      Entry(habitId: exercise.id, date: '2026-12-15', value: true, updatedAt: now),
      Entry(habitId: phone.id, date: '2026-12-15', value: 305.0, note: 'long call', updatedAt: now),
      Entry(habitId: movies.id, date: '2026-12-15', value: 'Inception', updatedAt: now),
      Entry(habitId: exercise.id, date: '2026-12-14', skipped: true, updatedAt: now),
    ]);
    await db.upsertDayNote(const DayNote(date: '2026-12-15', mood: 4, note: 'Good day'));

    final habits = await db.habits();
    expect(habits.length, t.habits.length);
    final sleepHours = habits.firstWhere((h) => h.name == 'Sleep Hours');
    expect(sleepHours.formula, isNotNull);
    expect(sleepHours.goal!.target, 420);

    final entries = await db.entries();
    expect(entries.length, 4);
    expect(entries.firstWhere((e) => e.habitId == phone.id).value, 305.0);
    expect(entries.firstWhere((e) => e.habitId == movies.id).value, 'Inception');
    expect(entries.firstWhere((e) => e.date == '2026-12-14').skipped, isTrue);

    // JSON backup → restore into a fresh database.
    final snapshot = BackupSnapshot(
      habits: habits,
      categories: await db.categories(),
      entries: entries,
      dayNotes: await db.dayNotes(),
    );
    final decoded = BackupSnapshot.decode(snapshot.encode());
    await db.clearAll();
    expect(await db.habits(), isEmpty);
    await db.restore(decoded);
    expect((await db.habits()).length, t.habits.length);
    expect((await db.entries()).length, 4);
    expect((await db.dayNotes()).single.mood, 4);
  });

  test('deleting a habit removes its entries', () async {
    final t = buildDefaultTemplate();
    await db.upsertHabits(t.habits);
    final h = t.habits.first;
    await db.upsertEntries([Entry(habitId: h.id, date: '2026-12-15', value: 30.0, updatedAt: DateTime.now())]);
    await db.deleteHabit(h.id);
    expect(await db.entries(), isEmpty);
  });

  test('rejects files that are not backups', () {
    expect(() => BackupSnapshot.decode('{"hello": 1}'), throwsFormatException);
    expect(() => BackupSnapshot.decode('not json'), throwsFormatException);
  });
}
