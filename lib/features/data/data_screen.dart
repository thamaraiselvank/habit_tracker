import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/backup.dart';
import '../../data/table_export.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import 'file_io.dart';

/// Backup, restore, export.
class DataScreen extends ConsumerStatefulWidget {
  const DataScreen({super.key});

  @override
  ConsumerState<DataScreen> createState() => _DataScreenState();
}

class _DataScreenState extends ConsumerState<DataScreen> {
  bool _busy = false;

  String get _stamp => DateFormat('yyyy-MM-dd').format(DateTime.now());

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } on FormatException catch (e) {
      if (mounted) showSnack(context, e.message);
    } catch (e) {
      if (mounted) showSnack(context, 'Something went wrong: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Uint8List _backupBytes() => Uint8List.fromList(utf8.encode(ref.read(appDataProvider.notifier).snapshot().encode()));

  Future<void> _shareBackup() => _run(() async {
    await shareBytes(_backupBytes(), 'habit-tracker-backup-$_stamp.json', mimeType: mimeJson);
  });

  Future<void> _saveBackup() => _run(() async {
    final ok = await saveBytes(_backupBytes(), 'habit-tracker-backup-$_stamp.json', mimeType: mimeJson);
    if (ok && mounted) showSnack(context, 'Backup saved');
  });

  Future<void> _restore() => _run(() async {
    final picked = await pickFile(extensions: ['json']);
    if (picked == null) return;
    final snapshot = BackupSnapshot.decode(utf8.decode(picked.$2));
    if (!mounted) return;
    final ok = await confirm(
      context,
      title: 'Restore this backup?',
      message:
          '${snapshot.habits.length} habits and ${snapshot.entries.length} logged values'
          '${snapshot.exportedAt == null ? '' : ' from ${DateFormat('d MMM yyyy').format(snapshot.exportedAt!)}'}.\n\n'
          'This replaces ALL current data on this phone.',
      confirmLabel: 'Replace & restore',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(appDataProvider.notifier).restore(snapshot);
    if (mounted) showSnack(context, 'Backup restored');
  });

  Future<void> _exportCsv() => _run(() async {
    final engine = ref.read(statsEngineProvider);
    final range = dataRange(engine, ref.read(todayProvider));
    if (range == null) {
      showSnack(context, 'Nothing logged yet');
      return;
    }
    final habits = ref.read(appDataProvider).habits;
    final rows = buildWideTable(engine, habits, range);
    final text = Csv(addBom: true).encode(rows);
    await shareBytes(Uint8List.fromList(utf8.encode(text)), 'habit-tracker-$_stamp.csv', mimeType: mimeCsv);
  });

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(appDataProvider);
    final entryCount = data.entries.values.fold<int>(0, (a, m) => a + m.length);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Backup & export')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
          children: [
            if (_busy) const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text(
                '${data.habits.length} habits · $entryCount logged values. '
                'Everything is stored only on this phone — keep a backup somewhere safe.',
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
            const SectionHeader('Backup (everything)'),
            _ActionTile(
              icon: Icons.ios_share,
              title: 'Share backup',
              subtitle: 'Send the .json backup to Drive, email, WhatsApp…',
              onTap: _shareBackup,
            ),
            _ActionTile(
              icon: Icons.save_alt,
              title: 'Save backup to phone',
              subtitle: 'Choose a folder, e.g. Downloads',
              onTap: _saveBackup,
            ),
            _ActionTile(
              icon: Icons.settings_backup_restore,
              title: 'Restore from backup',
              subtitle: 'Replace all data with a .json backup',
              onTap: _restore,
            ),
            const SectionHeader('Export'),
            _ActionTile(
              icon: Icons.table_chart_outlined,
              title: 'Export CSV',
              subtitle: 'One row per day, one column per habit — opens in Excel or Sheets',
              onTap: _exportCsv,
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        tileColor: Theme.of(context).colorScheme.surfaceContainerLow,
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        onTap: onTap,
      ),
    );
  }
}
