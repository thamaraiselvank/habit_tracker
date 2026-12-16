import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/habit.dart';
import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import '../insights/habit_detail_screen.dart';
import 'categories_sheet.dart';
import 'habit_form_screen.dart';

class HabitsScreen extends ConsumerWidget {
  const HabitsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appDataProvider);
    final active = data.activeHabits;
    final archived = data.habits.where((h) => h.archived).toList();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Habits'),
        actions: [
          IconButton(
            tooltip: 'Categories',
            icon: const Icon(Icons.folder_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CategoriesScreen())),
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'template') {
                final ok = await confirm(
                  context,
                  title: 'Add starter habits?',
                  message:
                      'Adds the habits from the original Excel sheet '
                      '(sleep, exercise, phone usage, reading, work hours…). '
                      'You can edit or delete any of them.',
                  confirmLabel: 'Add',
                );
                if (ok) await ref.read(appDataProvider.notifier).installDefaultTemplate();
              }
            },
            itemBuilder: (_) => const [PopupMenuItem(value: 'template', child: Text('Add starter habits'))],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'fab-habits',
        onPressed: () => _open(context, null),
        icon: const Icon(Icons.add),
        label: const Text('New habit'),
      ),
      body: data.habits.isEmpty
          ? EmptyState(
              icon: Icons.checklist,
              title: 'No habits yet',
              message: 'Create your first habit, or add the starter set based on your Excel sheet.',
              action: FilledButton.icon(
                onPressed: () => ref.read(appDataProvider.notifier).installDefaultTemplate(),
                icon: const Icon(Icons.auto_awesome),
                label: const Text('Use starter habits'),
              ),
            )
          : ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              buildDefaultDragHandles: false,
              itemCount: active.length,
              header: active.isEmpty
                  ? null
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                      child: Text(
                        'Drag ☰ to reorder · Tap to edit',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
              footer: archived.isEmpty
                  ? null
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SectionHeader('Archived (${archived.length})'),
                        for (final h in archived)
                          Opacity(
                            opacity: 0.6,
                            child: _HabitTile(habit: h, onTap: () => _open(context, h)),
                          ),
                      ],
                    ),
              onReorder: (from, to) {
                final list = [...active];
                if (to > from) to--;
                list.insert(to, list.removeAt(from));
                ref.read(appDataProvider.notifier).reorder([...list, ...archived]);
              },
              itemBuilder: (context, i) {
                final h = active[i];
                return _HabitTile(key: ValueKey(h.id), habit: h, index: i, onTap: () => _open(context, h));
              },
            ),
    );
  }

  void _open(BuildContext context, Habit? habit) {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitFormScreen(habit: habit)));
  }
}

class _HabitTile extends ConsumerWidget {
  const _HabitTile({super.key, required this.habit, required this.onTap, this.index});

  final Habit habit;
  final VoidCallback onTap;
  final int? index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = ref.watch(appDataProvider.select((d) => d.category(habit.categoryId)));
    final theme = Theme.of(context);
    final details = [habit.type.label, describeGoal(habit), habit.schedule.describe(), ?category?.name].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        tileColor: theme.colorScheme.surfaceContainerLow,
        contentPadding: const EdgeInsets.only(left: 12, right: 4),
        leading: HabitAvatar(habit),
        title: Text(habit.name),
        subtitle: Text(details, maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: onTap,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Insights',
              icon: const Icon(Icons.insights_outlined),
              onPressed: () =>
                  Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitDetailScreen(habitId: habit.id))),
            ),
            if (index != null)
              ReorderableDragStartListener(
                index: index!,
                child: const Padding(padding: EdgeInsets.all(8), child: Icon(Icons.drag_handle)),
              ),
          ],
        ),
      ),
    );
  }
}
