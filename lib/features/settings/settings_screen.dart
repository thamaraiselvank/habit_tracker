import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import '../../state/settings.dart';
import '../data/data_screen.dart';
import '../habits/categories_sheet.dart';

const appVersion = '1.0.0';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
        children: [
          const SectionHeader('Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.brightness_auto)),
                ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode)),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode)),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (s) => notifier.update(settings.copyWith(themeMode: s.first)),
            ),
          ),
          const SectionHeader('Days & weeks'),
          ListTile(
            leading: const Icon(Icons.nightlight_round),
            title: const Text('New day starts at'),
            subtitle: const Text(
              'Before this time, entries still count for the previous day '
              '(so a 1 AM bedtime belongs to last night)',
            ),
            trailing: Text(
              formatClock(settings.dayStartMinutes.toDouble()),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            onTap: () async {
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: settings.dayStartMinutes ~/ 60, minute: settings.dayStartMinutes % 60),
              );
              if (t != null) {
                final minutes = t.hour * 60 + t.minute;
                if (minutes > 8 * 60) {
                  if (context.mounted) showSnack(context, 'Pick a time between 00:00 and 08:00');
                  return;
                }
                await notifier.update(settings.copyWith(dayStartMinutes: minutes));
              }
            },
          ),
          ListTile(
            leading: const Icon(Icons.view_week_outlined),
            title: const Text('Week starts on'),
            trailing: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 1, label: Text('Mon')),
                ButtonSegment(value: 7, label: Text('Sun')),
              ],
              selected: {settings.weekStartsOn},
              onSelectionChanged: (s) => notifier.update(settings.copyWith(weekStartsOn: s.first)),
            ),
          ),
          const SectionHeader('Data'),
          ListTile(
            leading: const Icon(Icons.folder_outlined),
            title: const Text('Categories'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const CategoriesScreen())),
          ),
          ListTile(
            leading: const Icon(Icons.import_export),
            title: const Text('Backup, import & export'),
            subtitle: const Text('JSON backup, CSV / Excel'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DataScreen())),
          ),
          ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error),
            title: Text('Erase all data', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            subtitle: const Text('Deletes every habit and logged value on this phone'),
            onTap: () async {
              final ok = await confirm(
                context,
                title: 'Erase everything?',
                message: 'This cannot be undone. Make a backup first if you might need your data.',
                confirmLabel: 'Erase',
                destructive: true,
              );
              if (ok) {
                await ref.read(appDataProvider.notifier).clearAll();
                if (context.mounted) showSnack(context, 'All data erased');
              }
            },
          ),
          const SectionHeader('About'),
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('Habit Tracker'),
            subtitle: Text('Version $appVersion · Data stays on your phone'),
          ),
        ],
      ),
    );
  }
}
