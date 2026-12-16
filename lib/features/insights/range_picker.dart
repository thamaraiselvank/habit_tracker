import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../domain/utils/dates.dart';
import '../../state/app_state.dart';

/// Horizontal preset chips plus a custom range button.
class RangePickerBar extends ConsumerWidget {
  const RangePickerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(insightsRangeProvider);
    final notifier = ref.read(insightsRangeProvider.notifier);
    final today = ref.watch(todayProvider);
    final theme = Theme.of(context);
    final fmt = DateFormat('d MMM yyyy');

    const presets = [
      RangePreset.last7,
      RangePreset.last30,
      RangePreset.last90,
      RangePreset.thisWeek,
      RangePreset.thisMonth,
      RangePreset.lastMonth,
      RangePreset.thisYear,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              ActionChip(
                avatar: const Icon(Icons.date_range, size: 18),
                label: const Text('Custom'),
                backgroundColor: current.preset == RangePreset.custom ? theme.colorScheme.secondaryContainer : null,
                onPressed: () async {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: DateTime(2000),
                    lastDate: DateTime(today.year, today.month, today.day),
                    initialDateRange: DateTimeRange(
                      start: DateTime(current.range.start.year, current.range.start.month, current.range.start.day),
                      end: DateTime(current.range.end.year, current.range.end.month, current.range.end.day),
                    ),
                  );
                  if (picked != null) notifier.setCustom(DateRange(dayOf(picked.start), dayOf(picked.end)));
                },
              ),
              const SizedBox(width: 8),
              for (final p in presets) ...[
                ChoiceChip(
                  label: Text(p.label),
                  selected: current.preset == p,
                  onSelected: (_) => notifier.setPreset(p),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(
            '${fmt.format(current.range.start)} – ${fmt.format(current.range.end)} · ${current.range.length} days',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}
