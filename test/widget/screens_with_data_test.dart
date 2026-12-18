import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_tracker/app/app.dart';
import 'package:habit_tracker/data/app_database.dart';
import 'package:habit_tracker/domain/models/entry.dart';
import 'package:habit_tracker/domain/models/habit.dart';
import 'package:habit_tracker/domain/templates/default_template.dart';
import 'package:habit_tracker/domain/utils/dates.dart';
import 'package:habit_tracker/state/app_state.dart';
import 'package:habit_tracker/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 60 days of realistic data for the starter habits.
Future<AppDatabase> seededDatabase() async {
  final db = await AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi);
  final t = buildDefaultTemplate(now: DateTime.now().subtract(const Duration(days: 60)));
  await db.upsertCategories(t.categories);
  await db.upsertHabits(t.habits);
  final rnd = Random(7);
  final today = dayOf(DateTime.now());
  final entries = <Entry>[];
  for (var i = 60; i >= 1; i--) {
    final day = addDays(today, -i);
    final key = dateKey(day);
    for (final h in t.habits) {
      if (!h.schedule.includesWeekday(day.weekday)) continue;
      if (rnd.nextDouble() < 0.1) continue; // not logged
      final weekend = day.weekday >= 6;
      final Object? value = switch (h.type) {
        HabitType.boolean => rnd.nextDouble() < (weekend ? 0.4 : 0.8),
        HabitType.number => (rnd.nextInt(8) + 1).toDouble(),
        HabitType.duration => (rnd.nextInt(240) + 10).toDouble(),
        HabitType.time => switch (h.name) {
          'Sleep Time' => ((23 * 60 + rnd.nextInt(120)) % 1440).toDouble(),
          'Get up Time' => (6 * 60 + 30 + rnd.nextInt(90)).toDouble(),
          'Login (Work)' => (9 * 60 + rnd.nextInt(60)).toDouble(),
          _ => (18 * 60 + rnd.nextInt(90)).toDouble(),
        },
        HabitType.text => rnd.nextBool() ? 'Movie ${rnd.nextInt(100)}' : null,
        HabitType.computed => null,
      };
      if (value == null) continue;
      entries.add(Entry(habitId: h.id, date: key, value: value, updatedAt: DateTime.now()));
    }
  }
  await db.upsertEntries(entries);
  return db;
}

void main() {
  sqfliteFfiInit();

  testWidgets('every screen renders with two months of data', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(seededDatabase))!;
    final data = (await tester.runAsync(() => AppData.load(db)))!;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          initialDataProvider.overrideWithValue(data),
        ],
        child: const HabitTrackerApp(),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> scrollAll() async {
      final scrollable = find.byType(Scrollable);
      if (scrollable.evaluate().isEmpty) return;
      for (var i = 0; i < 12; i++) {
        await tester.drag(scrollable.first, const Offset(0, -600));
        await tester.pumpAndSettle();
      }
    }

    // Today: go back a day.
    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    expect(find.text('Yesterday'), findsOneWidget);
    await scrollAll();

    // History: calendar (pick a past day), habit strips, previous month, table.
    await tester.tap(find.text('History').last);
    await tester.pumpAndSettle();
    expect(find.text('Perfect days'), findsOneWidget);
    expect(find.text('Edit day'), findsOneWidget);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15').first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining(', 15 '), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining(', 15 '), findsOneWidget);
    await scrollAll();
    await tester.tap(find.text('Habits').first);
    await tester.pumpAndSettle();
    expect(find.text('Exercise'), findsWidgets);
    await scrollAll();
    await tester.tap(find.text('Table'));
    await tester.pumpAndSettle();
    expect(find.text('Day'), findsOneWidget);
    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();

    // Insights dashboard across several ranges.
    await tester.tap(find.text('Insights').last);
    await tester.pumpAndSettle();
    expect(find.text('Overall score'), findsOneWidget);
    expect(find.text('Your days'), findsOneWidget);
    final chips = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.right).first;
    for (final preset in ['Last 7 days', 'Last 90 days', 'This month', 'This year']) {
      await tester.scrollUntilVisible(find.text(preset), 150, scrollable: chips);
      await tester.tap(find.text(preset));
      await tester.pumpAndSettle();
    }
    await tester.scrollUntilVisible(find.text('Last 30 days'), -150, scrollable: chips);
    await tester.tap(find.text('Last 30 days'));
    await tester.pumpAndSettle();
    await scrollAll();

    // Habit detail screens (yes/no, duration, time, calculated, tracking only).
    await tester.tap(find.text('Habits').last);
    await tester.pumpAndSettle();
    final habitList = find.descendant(of: find.byType(ReorderableListView), matching: find.byType(Scrollable)).first;
    for (final name in ['Sleep Time', 'Sleep Hours', 'Exercise', 'Phone Usage', 'Movies count']) {
      await tester.scrollUntilVisible(find.text(name), 300, scrollable: habitList);
      final tile = find.ancestor(of: find.text(name), matching: find.byType(ListTile));
      await tester.tap(find.descendant(of: tile, matching: find.byTooltip('Insights')));
      await tester.pumpAndSettle();
      expect(find.text('Calendar'), findsOneWidget);
      await scrollAll();
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    // Habit form for a calculated habit.
    await tester.scrollUntilVisible(find.text('Sleep Hours'), -300, scrollable: habitList);
    await tester.tap(find.text('Sleep Hours'));
    await tester.pumpAndSettle();
    expect(find.text('Edit habit'), findsOneWidget);
    await scrollAll();
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Settings → data → import.
    await tester.tap(find.text('Settings').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Backup, import & export'));
    await tester.pumpAndSettle();
    expect(find.text('Export to Excel'), findsOneWidget);
    await tester.tap(find.text('Import from Excel / CSV'));
    await tester.pumpAndSettle();
    expect(find.text('Choose file'), findsOneWidget);

    await tester.runAsync(db.close);
  });
}
