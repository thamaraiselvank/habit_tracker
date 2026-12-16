import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../data/backup.dart';
import '../../data/excel_export.dart';
import '../../data/table_export.dart';
import '../../domain/utils/dates.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import 'file_io.dart';
import 'import_screen.dart';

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

  /// Asks which period to export. Null when cancelled.
  Future<DateRange?> _askRange(String title) async {
    final engine = ref.read(statsEngineProvider);
    final today = ref.read(todayProvider);
    final all = dataRange(engine, today);
    if (all == null) {
      showSnack(context, 'Nothing logged yet');
      return null;
    }
    final insights = ref.read(insightsRangeProvider);
    final fmt = DateFormat('d MMM yyyy');
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(title, style: Theme.of(ctx).textTheme.titleMedium),
            ),
            ListTile(
              leading: const Icon(Icons.all_inclusive),
              title: const Text('All data'),
              subtitle: Text('${fmt.format(all.start)} – ${fmt.format(all.end)}'),
              onTap: () => Navigator.pop(ctx, 'all'),
            ),
            ListTile(
              leading: const Icon(Icons.insights),
              title: Text(insights.preset.label),
              subtitle: Text('${fmt.format(insights.range.start)} – ${fmt.format(insights.range.end)}'),
              onTap: () => Navigator.pop(ctx, 'insights'),
            ),
            ListTile(
              leading: const Icon(Icons.date_range),
              title: const Text('Choose dates…'),
              onTap: () => Navigator.pop(ctx, 'custom'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return null;
    switch (choice) {
      case 'all':
        return all;
      case 'insights':
        return insights.range;
      case 'custom':
        final picked = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2000),
          lastDate: DateTime(today.year, today.month, today.day),
        );
        return picked == null ? null : DateRange(dayOf(picked.start), dayOf(picked.end));
    }
    return null;
  }

  Future<void> _exportExcel() async {
    final range = await _askRange('Export to Excel');
    if (range == null) return;
    await _run(() async {
      final engine = ref.read(statsEngineProvider);
      final habits = ref.read(appDataProvider).habits;
      final bytes = buildWorkbook(engine, habits, range);
      await shareBytes(
        bytes,
        'habit-tracker-${dateKey(range.start)}-to-${dateKey(range.end)}.xlsx',
        mimeType: mimeXlsx,
      );
    });
  }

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
            const SectionHeader('Import'),
            _ActionTile(
              icon: Icons.upload_file,
              title: 'Import from Excel / CSV',
              subtitle: 'Bring in your old sheet — match columns to habits first',
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ImportScreen())),
            ),
            const SectionHeader('Export'),
            _ActionTile(
              icon: Icons.grid_on,
              title: 'Export to Excel',
              subtitle: 'Entries sheet + summary with consistency, streaks and averages',
              onTap: _exportExcel,
            ),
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
