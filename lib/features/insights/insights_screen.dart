import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../domain/utils/dates.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import 'habit_detail_screen.dart';

/// Streaks and completion rates for every habit.
class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appDataProvider);
    final engine = ref.watch(statsEngineProvider);
    final today = ref.watch(todayProvider);
    final habits = data.activeHabits.where((h) => !h.trackOnly).toList();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: habits.isEmpty
          ? const EmptyState(
              icon: Icons.insights,
              title: 'No insights yet',
              message: 'Add habits and log a few days to see streaks and consistency.',
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
              children: [
                for (final h in habits)
                  Builder(
                    builder: (context) {
                      final s = engine.streak(h);
                      final r7 = engine.rangeStats(h, DateRange.lastDays(today, 7)).rate;
                      final r30 = engine.rangeStats(h, DateRange.lastDays(today, 30)).rate;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          tileColor: theme.colorScheme.surfaceContainerLow,
                          leading: HabitAvatar(h),
                          title: Text(h.name),
                          subtitle: Text('🔥 ${s.current} ${s.unit} · best ${s.best} · 7 days ${percent(r7)}'),
                          trailing: Text(
                            percent(r30),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: StatusColors.forRate(r30),
                            ),
                          ),
                          onTap: () =>
                              Navigator.of(context)
                                  .push(MaterialPageRoute(builder: (_) => HabitDetailScreen(habitId: h.id))),
                        ),
                      );
                    },
                  ),
              ],
            ),
    );
  }
}
