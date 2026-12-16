import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../domain/models/category.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';

/// Creates (when [category] is null) or edits a category. Returns it.
Future<Category?> showCategoryEditor(BuildContext context, WidgetRef ref, {Category? category}) async {
  final name = TextEditingController(text: category?.name ?? '');
  var color = category?.color ?? habitPalette[ref.read(appDataProvider).categories.length % habitPalette.length];
  final result = await showDialog<(String, int)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        title: Text(category == null ? 'New category' : 'Edit category'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Morning'),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in habitPalette)
                  GestureDetector(
                    onTap: () => setState(() => color = c),
                    child: CircleAvatar(
                      radius: 15,
                      backgroundColor: Color(c),
                      child: color == c ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
                    ),
                  ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (name.text.trim().isEmpty) return;
              Navigator.pop(ctx, (name.text.trim(), color));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  name.dispose();
  if (result == null) return null;
  final notifier = ref.read(appDataProvider.notifier);
  if (category == null) return notifier.addCategory(result.$1, result.$2);
  final updated = category.copyWith(name: result.$1, color: result.$2);
  await notifier.saveCategory(updated);
  return updated;
}

class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(appDataProvider);
    final categories = data.categories;
    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      floatingActionButton: FloatingActionButton(
        heroTag: 'fab-categories',
        onPressed: () => showCategoryEditor(context, ref),
        child: const Icon(Icons.add),
      ),
      body: categories.isEmpty
          ? const EmptyState(
              icon: Icons.folder_outlined,
              title: 'No categories yet',
              message: 'Categories group habits on the Today screen (Morning, Health, Night…).',
            )
          : ReorderableListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              itemCount: categories.length,
              onReorder: (from, to) async {
                final list = [...categories];
                if (to > from) to--;
                list.insert(to, list.removeAt(from));
                final n = ref.read(appDataProvider.notifier);
                for (var i = 0; i < list.length; i++) {
                  await n.saveCategory(list[i].copyWith(sortOrder: i));
                }
              },
              itemBuilder: (context, i) {
                final c = categories[i];
                final count = data.habits.where((h) => h.categoryId == c.id).length;
                return ListTile(
                  key: ValueKey(c.id),
                  leading: CircleAvatar(backgroundColor: Color(c.color), radius: 10),
                  title: Text(c.name),
                  subtitle: Text('$count habit${count == 1 ? '' : 's'}'),
                  onTap: () => showCategoryEditor(context, ref, category: c),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          final ok = await confirm(
                            context,
                            title: 'Delete “${c.name}”?',
                            message: 'Its habits are kept and moved to “No category”.',
                            confirmLabel: 'Delete',
                            destructive: true,
                          );
                          if (ok) await ref.read(appDataProvider.notifier).deleteCategory(c.id);
                        },
                      ),
                      ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
