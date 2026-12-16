import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/app_database.dart';
import '../data/backup.dart';
import '../domain/models/category.dart';
import '../domain/models/entry.dart';
import '../domain/models/habit.dart';
import '../domain/stats/stats_engine.dart';
import '../domain/templates/default_template.dart';
import '../domain/utils/dates.dart';
import 'settings.dart';

const uuid = Uuid();

/// Everything the UI shows, kept in memory. Personal habit data is small
/// (tens of thousands of entries at most), so reading it once at start-up
/// and updating it alongside each database write keeps the app instant.
class AppData {
  AppData({
    required this.habits,
    required this.categories,
    required this.entries,
    required this.dayNotes,
    this.revision = 0,
  });

  final List<Habit> habits;
  final List<Category> categories;

  /// habitId → date → entry.
  final Map<String, Map<String, Entry>> entries;
  final Map<String, DayNote> dayNotes;

  /// Bumped on every change so listeners rebuild.
  final int revision;

  List<Habit> get activeHabits => habits.where((h) => !h.archived).toList();

  Habit? habit(String id) {
    for (final h in habits) {
      if (h.id == id) return h;
    }
    return null;
  }

  Category? category(String? id) {
    if (id == null) return null;
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  AppData next({List<Habit>? habits, List<Category>? categories}) => AppData(
    habits: habits ?? this.habits,
    categories: categories ?? this.categories,
    entries: entries,
    dayNotes: dayNotes,
    revision: revision + 1,
  );

  static Future<AppData> load(AppDatabase db) async {
    final entries = <String, Map<String, Entry>>{};
    for (final e in await db.entries()) {
      (entries[e.habitId] ??= {})[e.date] = e;
    }
    return AppData(
      habits: await db.habits(),
      categories: await db.categories(),
      entries: entries,
      dayNotes: {for (final n in await db.dayNotes()) n.date: n},
    );
  }
}

/// Overridden in `main()`.
final databaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError('override in main'));

/// Overridden in `main()` with the data loaded at start-up.
final initialDataProvider = Provider<AppData>((ref) => throw UnimplementedError('override in main'));

class AppDataNotifier extends Notifier<AppData> {
  AppDatabase get _db => ref.read(databaseProvider);

  @override
  AppData build() => ref.read(initialDataProvider);

  // ------------------------------------------------------------- habits

  Future<void> saveHabit(Habit habit) async {
    await _db.upsertHabits([habit]);
    final list = [...state.habits];
    final i = list.indexWhere((h) => h.id == habit.id);
    if (i >= 0) {
      list[i] = habit;
    } else {
      list.add(habit);
    }
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    state = state.next(habits: list);
  }

  int get nextSortOrder =>
      state.habits.isEmpty ? 0 : state.habits.map((h) => h.sortOrder).reduce((a, b) => a > b ? a : b) + 1;

  Future<void> deleteHabit(String id) async {
    await _db.deleteHabit(id);
    state.entries.remove(id);
    state = state.next(habits: state.habits.where((h) => h.id != id).toList());
  }

  /// Saves a new order for [ordered] (a subset is fine; others keep theirs).
  Future<void> reorder(List<Habit> ordered) async {
    final updated = [for (var i = 0; i < ordered.length; i++) ordered[i].copyWith(sortOrder: i)];
    await _db.upsertHabits(updated);
    final byId = {for (final h in updated) h.id: h};
    final list = [for (final h in state.habits) byId[h.id] ?? h]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    state = state.next(habits: list);
  }

  // ------------------------------------------------------------- categories

  Future<Category> addCategory(String name, int color) async {
    final c = Category(id: uuid.v4(), name: name, color: color, sortOrder: state.categories.length);
    await saveCategory(c);
    return c;
  }

  Future<void> saveCategory(Category c) async {
    await _db.upsertCategories([c]);
    final list = [...state.categories];
    final i = list.indexWhere((x) => x.id == c.id);
    if (i >= 0) {
      list[i] = c;
    } else {
      list.add(c);
    }
    list.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    state = state.next(categories: list);
  }

  Future<void> deleteCategory(String id) async {
    await _db.deleteCategory(id);
    state = state.next(
      categories: state.categories.where((c) => c.id != id).toList(),
      habits: [for (final h in state.habits) h.categoryId == id ? h.copyWith(clearCategory: true) : h],
    );
  }

  // ------------------------------------------------------------- entries

  Entry? entry(String habitId, String date) => state.entries[habitId]?[date];

  /// Sets (or clears, when [value] is null) a habit's value for a day.
  Future<void> setValue(String habitId, String date, Object? value) async {
    final old = entry(habitId, date);
    if (value == null && (old == null || (!old.skipped && (old.note ?? '').isEmpty))) {
      await _removeEntry(habitId, date);
      return;
    }
    final e = Entry(
      habitId: habitId,
      date: date,
      value: value,
      skipped: value == null ? (old?.skipped ?? false) : false,
      note: old?.note,
      updatedAt: DateTime.now(),
    );
    await _putEntries([e]);
  }

  Future<void> setSkipped(String habitId, String date, bool skipped) async {
    final old = entry(habitId, date);
    final e = Entry(
      habitId: habitId,
      date: date,
      value: skipped ? null : old?.value,
      skipped: skipped,
      note: old?.note,
      updatedAt: DateTime.now(),
    );
    if (!skipped && e.value == null && (e.note ?? '').isEmpty) {
      await _removeEntry(habitId, date);
    } else {
      await _putEntries([e]);
    }
  }

  Future<void> setNote(String habitId, String date, String? note) async {
    final old = entry(habitId, date);
    final clean = (note ?? '').trim();
    final e = Entry(
      habitId: habitId,
      date: date,
      value: old?.value,
      skipped: old?.skipped ?? false,
      note: clean.isEmpty ? null : clean,
      updatedAt: DateTime.now(),
    );
    if (e.value == null && !e.skipped && e.note == null) {
      await _removeEntry(habitId, date);
    } else {
      await _putEntries([e]);
    }
  }

  Future<void> _removeEntry(String habitId, String date) async {
    await _db.deleteEntry(habitId, date);
    state.entries[habitId]?.remove(date);
    state = state.next();
  }

  Future<void> _putEntries(List<Entry> list) async {
    await _db.upsertEntries(list);
    for (final e in list) {
      (state.entries[e.habitId] ??= {})[e.date] = e;
    }
    state = state.next();
  }

  /// Bulk import: creates [newHabits] / [newCategories] and writes [entries].
  Future<void> importData({
    List<Category> newCategories = const [],
    List<Habit> newHabits = const [],
    required List<Entry> entries,
  }) async {
    if (newCategories.isNotEmpty) await _db.upsertCategories(newCategories);
    if (newHabits.isNotEmpty) await _db.upsertHabits(newHabits);
    await _db.upsertEntries(entries);
    for (final e in entries) {
      (state.entries[e.habitId] ??= {})[e.date] = e;
    }
    state = state.next(
      categories: [...state.categories, ...newCategories],
      habits: [...state.habits, ...newHabits]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
    );
  }

  // ------------------------------------------------------------- day notes

  Future<void> setDayNote(DayNote note) async {
    await _db.upsertDayNote(note);
    if (note.isEmpty) {
      state.dayNotes.remove(note.date);
    } else {
      state.dayNotes[note.date] = note;
    }
    state = state.next();
  }

  // ------------------------------------------------------------- whole data

  /// Adds the starter habits from the original Excel sheet. Categories with
  /// the same name are reused.
  Future<void> installDefaultTemplate() async {
    final t = buildDefaultTemplate(startSortOrder: nextSortOrder);
    final existing = {for (final c in state.categories) c.name.toLowerCase(): c};
    final remap = <String, String>{};
    final newCats = <Category>[];
    for (final c in t.categories) {
      final match = existing[c.name.toLowerCase()];
      if (match != null) {
        remap[c.id] = match.id;
      } else {
        newCats.add(c.copyWith(sortOrder: state.categories.length + newCats.length));
      }
    }
    final habits = [
      for (final h in t.habits) remap.containsKey(h.categoryId) ? h.copyWith(categoryId: remap[h.categoryId]) : h,
    ];
    await importData(newCategories: newCats, newHabits: habits, entries: const []);
  }

  BackupSnapshot snapshot() => BackupSnapshot(
    habits: state.habits,
    categories: state.categories,
    entries: [for (final m in state.entries.values) ...m.values],
    dayNotes: state.dayNotes.values.toList(),
    settings: ref.read(settingsProvider).toJson(),
  );

  Future<void> restore(BackupSnapshot s) async {
    await _db.restore(s);
    if (s.settings.isNotEmpty) {
      await ref.read(settingsProvider.notifier).update(AppSettings.fromJson(s.settings));
    }
    state = (await AppData.load(_db)).next();
  }

  Future<void> clearAll() async {
    await _db.clearAll();
    state = AppData(habits: [], categories: [], entries: {}, dayNotes: {}, revision: state.revision + 1);
  }
}

final appDataProvider = NotifierProvider<AppDataNotifier, AppData>(AppDataNotifier.new);

/// The logical "today". Refreshed when the app comes back to the foreground.
class TodayNotifier extends Notifier<DateTime> {
  @override
  DateTime build() => logicalToday(DateTime.now(), ref.watch(settingsProvider).dayStartMinutes);

  void refresh() {
    final now = logicalToday(DateTime.now(), ref.read(settingsProvider).dayStartMinutes);
    if (now != state) state = now;
  }
}

final todayProvider = NotifierProvider<TodayNotifier, DateTime>(TodayNotifier.new);

final statsEngineProvider = Provider<StatsEngine>((ref) {
  final data = ref.watch(appDataProvider);
  final settings = ref.watch(settingsProvider);
  return StatsEngine(
    habits: data.habits,
    entriesByHabit: data.entries,
    today: ref.watch(todayProvider),
    dayStartMinutes: settings.dayStartMinutes,
    weekStartsOn: settings.weekStartsOn,
  );
});

// ------------------------------------------------------------- date range

enum RangePreset {
  last7('Last 7 days'),
  last30('Last 30 days'),
  last90('Last 90 days'),
  thisWeek('This week'),
  thisMonth('This month'),
  lastMonth('Last month'),
  thisYear('This year'),
  custom('Custom');

  const RangePreset(this.label);
  final String label;
}

class InsightsRange {
  const InsightsRange(this.preset, this.range);

  final RangePreset preset;
  final DateRange range;
}

DateRange rangeForPreset(RangePreset p, DateTime today, int weekStartsOn) => switch (p) {
  RangePreset.last7 => DateRange.lastDays(today, 7),
  RangePreset.last30 || RangePreset.custom => DateRange.lastDays(today, 30),
  RangePreset.last90 => DateRange.lastDays(today, 90),
  RangePreset.thisWeek => DateRange(startOfWeek(today, weekStartsOn), today),
  RangePreset.thisMonth => DateRange(DateTime.utc(today.year, today.month, 1), today),
  RangePreset.lastMonth => DateRange(
    DateTime.utc(today.year, today.month - 1, 1),
    DateTime.utc(today.year, today.month, 0),
  ),
  RangePreset.thisYear => DateRange(DateTime.utc(today.year, 1, 1), today),
};

class InsightsRangeNotifier extends Notifier<InsightsRange> {
  @override
  InsightsRange build() {
    final today = ref.watch(todayProvider);
    final week = ref.watch(settingsProvider.select((s) => s.weekStartsOn));
    return InsightsRange(RangePreset.last30, rangeForPreset(RangePreset.last30, today, week));
  }

  void setPreset(RangePreset p) {
    final today = ref.read(todayProvider);
    final week = ref.read(settingsProvider).weekStartsOn;
    state = InsightsRange(p, rangeForPreset(p, today, week));
  }

  void setCustom(DateRange r) => state = InsightsRange(RangePreset.custom, r);
}

final insightsRangeProvider = NotifierProvider<InsightsRangeNotifier, InsightsRange>(InsightsRangeNotifier.new);
