import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:habit_tracker/app/app.dart';
import 'package:habit_tracker/data/app_database.dart';
import 'package:habit_tracker/state/app_state.dart';
import 'package:habit_tracker/state/settings.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  testWidgets('install starter habits and log one', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = await tester.runAsync(
      () => AppDatabase.open(path: inMemoryDatabasePath, factory: databaseFactoryFfi),
    );
    final data = await tester.runAsync(() => AppData.load(db!));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db!),
          initialDataProvider.overrideWithValue(data!),
        ],
        child: const HabitTrackerApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Start tracking your habits'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Use starter habits'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();

    expect(find.text('Sleep Time'), findsOneWidget);
    expect(find.textContaining('done'), findsWidgets);

    // Tap "Exercise" to mark it done.
    await tester.scrollUntilVisible(find.text('Exercise'), 200, scrollable: find.byType(Scrollable).first);
    await tester.runAsync(() async {
      await tester.tap(find.text('Exercise'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check), findsWidgets);

    // Visit every tab.
    for (final tab in ['History', 'Insights', 'Habits', 'Settings']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
    }
    expect(find.text('Backup, import & export'), findsOneWidget);
    await tester.runAsync(() => db.close());
  });
}
