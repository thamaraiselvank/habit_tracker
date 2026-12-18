import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../domain/models/habit.dart';
import '../../domain/stats/stats_engine.dart';
import '../../domain/utils/dates.dart';
import '../../domain/utils/values.dart';
import '../../shared/widgets.dart';
import '../../state/app_state.dart';
import 'charts.dart';
import 'habit_detail_screen.dart';
import 'range_picker.dart';

/// Everything computed for the selected range, in one place.
class InsightsReport {
  InsightsReport(this.engine, this.range, this.habits) {
    for (final h in habits) {
      final i = engine.insight(h, range);
      if (h.trackOnly) {
        if (i.stats.numeric != null) tracked.add(i);
      } else {
        all.add(i);
      }
    }
    all.sort((a, b) => (b.stats.rate ?? -1).compareTo(a.stats.rate ?? -1));
    scores = engine.dayScores(range);
    overall = engine.overallScore(range);
    previousOverall = engine.overallScore(range.previous());
    weekdays = engine.overallWeekdayRates(range);
    correlations = engine.correlations(range);
    summary = engine.periodSummary(range);
    weeks = engine.weeklyScores(range);
  }

  final StatsEngine engine;
  final DateRange range;
  final List<Habit> habits;
  final all = <HabitInsight>[];
  final tracked = <HabitInsight>[];
  late final List<DayScore> scores;
  late final double? overall;
  late final double? previousOverall;
  late final Map<int, double?> weekdays;
  late final List<Correlation> correlations;
  late final PeriodSummary summary;
  late final List<PeriodScore> weeks;

  List<HabitInsight> bucket(ConsistencyBucket b) => all.where((i) => i.bucket == b).toList();
  List<HabitInsight> get breaking => all.where((i) => i.isBreaking).toList();
}

final insightsReportProvider = Provider<InsightsReport>((ref) {
  final engine = ref.watch(statsEngineProvider);
  final range = ref.watch(insightsRangeProvider).range;
  final habits = ref.watch(appDataProvider).activeHabits;
  return InsightsReport(engine, range, habits);
});

class InsightsScreen extends ConsumerWidget {
  const InsightsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habits = ref.watch(appDataProvider.select((d) => d.activeHabits.isNotEmpty));
    if (!habits) {
      return Scaffold(
        appBar: AppBar(title: const Text('Insights')),
        body: const EmptyState(
          icon: Icons.insights,
          title: 'No insights yet',
          message: 'Add habits and log a few days to see where you are consistent and what is slipping.',
        ),
      );
    }
    final report = ref.watch(insightsReportProvider);
    final weekStart = ref.watch(statsEngineProvider).weekStartsOn;

    return Scaffold(
      appBar: AppBar(title: const Text('Insights')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const RangePickerBar(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _OverallCard(report: report),
                ..._highlights(context, report),
                const SectionHeader('Your days'),
                _DaysCard(report: report),
                if (report.weeks.length >= 2) ...[
                  const SectionHeader('Week by week'),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                      child: WeeklyScoreChart(weeks: report.weeks),
                    ),
                  ),
                ],
                if (report.breaking.isNotEmpty) ...[
                  const SectionHeader('⚠️ Slipping', color: StatusColors.fail),
                  for (final i in report.breaking) _HabitRateRow(insight: i, showReason: true),
                ],
                for (final b in [
                  ConsistencyBucket.consistent,
                  ConsistencyBucket.building,
                  ConsistencyBucket.struggling,
                  ConsistencyBucket.noData,
                ])
                  if (report.bucket(b).isNotEmpty) ...[
                    SectionHeader(
                      '${b.label} (${report.bucket(b).length})',
                      color: StatusColors.forBucket(b),
                      trailing: Text(switch (b) {
                        ConsistencyBucket.consistent => '≥ 80%',
                        ConsistencyBucket.building => '50–79%',
                        ConsistencyBucket.struggling => '< 50%',
                        ConsistencyBucket.noData => '',
                      }, style: Theme.of(context).textTheme.labelSmall),
                    ),
                    for (final i in report.bucket(b)) _HabitRateRow(insight: i),
                  ],
                if (report.weekdays.values.any((v) => v != null)) ...[
                  const SectionHeader('By day of week'),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                      child: WeekdayChart(rates: report.weekdays, weekStartsOn: weekStart),
                    ),
                  ),
                ],
                const SectionHeader('Connections'),
                _CorrelationsCard(correlations: report.correlations),
                if (report.tracked.isNotEmpty) ...[
                  const SectionHeader('Tracked values (averages)'),
                  Card(
                    child: Column(
                      children: [
                        for (final i in report.tracked)
                          ListTile(
                            leading: HabitAvatar(i.habit, size: 36),
                            title: Text(i.habit.name),
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Range ${formatAggregate(i.habit, i.stats.numeric!.min)} – '
                                  '${formatAggregate(i.habit, i.stats.numeric!.max)} · ${i.stats.numeric!.count} days',
                                ),
                                const SizedBox(height: 6),
                                Sparkline(
                                  values: [for (final k in report.range.keys) report.engine.numericValue(i.habit, k)],
                                  color: i.habit.color == null ? null : Color(i.habit.color!),
                                ),
                              ],
                            ),
                            trailing: Text(
                              formatAggregate(i.habit, i.stats.numeric!.average),
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            onTap: () => _openDetail(context, i.habit),
                          ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _highlights(BuildContext context, InsightsReport r) {
    final items = <(IconData, Color, String)>[];
    final rated = r.all.where((i) => i.stats.rate != null && i.stats.attempts >= 3).toList();
    if (rated.isNotEmpty) {
      final best = rated.first;
      if (best.stats.rate! >= 0.6) {
        items.add((
          Icons.emoji_events_outlined,
          StatusColors.success,
          'Most consistent: ${best.habit.name} — ${percent(best.stats.rate)} of days.',
        ));
      }
      final worst = rated.last;
      if (worst != best && worst.stats.rate! < 0.6) {
        items.add((
          Icons.flag_outlined,
          StatusColors.fail,
          'Needs attention: ${worst.habit.name} — only ${percent(worst.stats.rate)} of days.',
        ));
      }
      final improved = [...rated.where((i) => (i.change ?? 0) >= 0.15)]..sort((a, b) => b.change!.compareTo(a.change!));
      if (improved.isNotEmpty) {
        final i = improved.first;
        items.add((
          Icons.trending_up,
          StatusColors.building,
          '${i.habit.name} improved by ${(i.change! * 100).round()} points vs the previous period.',
        ));
      }
    }
    final streaks = [...r.all.where((i) => i.streak.current >= 3)]
      ..sort((a, b) => b.streak.current.compareTo(a.streak.current));
    if (streaks.isNotEmpty) {
      final s = streaks.first;
      items.add((
        Icons.local_fire_department,
        StatusColors.warning,
        'Longest active streak: ${s.habit.name} — ${s.streak.current} ${s.streak.unit}. Keep it going!',
      ));
    }
    final wd = r.weekdays.entries.where((e) => e.value != null).toList()..sort((a, b) => a.value!.compareTo(b.value!));
    if (wd.length >= 5 && wd.last.value! - wd.first.value! >= 0.15) {
      items.add((
        Icons.calendar_today_outlined,
        StatusColors.building,
        '${_dayName(wd.first.key)}s are your toughest day (${percent(wd.first.value)}), '
            '${_dayName(wd.last.key)}s your best (${percent(wd.last.value)}).',
      ));
    }
    if (items.isEmpty) {
      items.add((
        Icons.lightbulb_outline,
        Theme.of(context).colorScheme.primary,
        'Log a few more days and personalised insights will appear here.',
      ));
    }
    return [
      const SectionHeader('Highlights'),
      for (final (icon, color, text) in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(16)),
            child: Row(
              children: [
                Icon(icon, color: color),
                const SizedBox(width: 12),
                Expanded(child: Text(text)),
              ],
            ),
          ),
        ),
    ];
  }
}

String _dayName(int weekday) =>
    const ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'][weekday - 1];

void _openDetail(BuildContext context, Habit habit) {
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => HabitDetailScreen(habitId: habit.id)));
}

class _OverallCard extends StatelessWidget {
  const _OverallCard({required this.report});

  final InsightsReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final overall = report.overall;
    final prev = report.previousOverall;
    final change = overall == null || prev == null ? null : overall - prev;
    final points = [for (final s in report.scores) (s.day, s.score == null ? null : s.score! * 100)];

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ProgressRing(
                  value: overall ?? 0,
                  size: 76,
                  stroke: 8,
                  color: StatusColors.forRate(overall),
                  child: Text(
                    percent(overall),
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Overall score', style: theme.textTheme.titleMedium),
                      Text(
                        'Share of planned habits you completed',
                        style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                      if (change != null) ...[
                        const SizedBox(height: 6),
                        _ChangeBadge(change: change, suffix: ' vs previous ${report.range.length} days'),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            TrendChart(
              points: points,
              format: (v) => '${v.round()}%',
              minY: 0,
              maxY: 100,
              height: 160,
              color: StatusColors.forRate(overall),
            ),
          ],
        ),
      ),
    );
  }
}

class _DaysCard extends StatelessWidget {
  const _DaysCard({required this.report});

  final InsightsReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = report.summary;
    final elapsed = report.range.end.isAfter(report.engine.today)
        ? (report.engine.today.isBefore(report.range.start)
              ? 0
              : daysBetween(report.range.start, report.engine.today) + 1)
        : report.range.length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: StatPill(
                    label: 'Perfect days',
                    value: '${s.perfectDays}',
                    icon: Icons.star_rounded,
                    color: StatusColors.success,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatPill(
                    label: 'Days logged',
                    value: '${s.daysLogged}/$elapsed',
                    icon: Icons.edit_calendar_outlined,
                    color: StatusColors.building,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatPill(
                    label: 'Best run',
                    value: '${s.bestPerfectRun}',
                    icon: Icons.local_fire_department,
                    color: StatusColors.warning,
                  ),
                ),
              ],
            ),
            if (s.scoredDays > 0) ...[
              const SizedBox(height: 14),
              Text('How your days went', style: theme.textTheme.labelLarge),
              const SizedBox(height: 6),
              DayQualityBar(summary: s),
            ],
            const SizedBox(height: 16),
            Text('Day by day', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            ScoreHeatmap(range: report.range),
          ],
        ),
      ),
    );
  }
}

class _ChangeBadge extends StatelessWidget {
  const _ChangeBadge({required this.change, this.suffix = ''});

  final double change;
  final String suffix;

  @override
  Widget build(BuildContext context) {
    final pts = (change * 100).round();
    final color = pts > 0
        ? StatusColors.success
        : pts < 0
        ? StatusColors.fail
        : StatusColors.neutral;
    final icon = pts > 0
        ? Icons.arrow_upward
        : pts < 0
        ? Icons.arrow_downward
        : Icons.remove;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        Flexible(
          child: Text(
            '${pts.abs()} pts$suffix',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _HabitRateRow extends StatelessWidget {
  const _HabitRateRow({required this.insight, this.showReason = false});

  final HabitInsight insight;
  final bool showReason;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rate = insight.stats.rate;
    final s = insight.streak;
    final subtitle = showReason && insight.breakingReason != null
        ? insight.breakingReason!
        : rate == null
        ? 'No planned days in this period'
        : '${insight.stats.success} of ${insight.stats.attempts}'
              '${s.current >= 2 ? ' · 🔥 ${s.current} ${s.unit}' : ''}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openDetail(context, insight.habit),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                HabitAvatar(insight.habit, size: 38),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(insight.habit.name, style: theme.textTheme.titleSmall, overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: rate ?? 0,
                          minHeight: 6,
                          color: StatusColors.forRate(rate),
                          backgroundColor: theme.colorScheme.surfaceContainerHighest,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: showReason ? StatusColors.fail : theme.colorScheme.onSurfaceVariant,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      percent(rate),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: StatusColors.forRate(rate),
                      ),
                    ),
                    if (insight.change != null) _ChangeBadge(change: insight.change!),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CorrelationsCard extends StatelessWidget {
  const _CorrelationsCard({required this.correlations});

  final List<Correlation> correlations;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (correlations.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No clear connections between habits yet. With a few weeks of data this shows things like '
            '“on days with No Phone After 10PM you sleep 40 minutes more”.',
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }
    return Card(
      child: Column(
        children: [
          for (final c in correlations)
            ListTile(
              leading: Icon(
                c.strength > 0 ? Icons.north_east : Icons.south_east,
                color: c.strength > 0 ? StatusColors.success : StatusColors.fail,
              ),
              title: Text(_sentence(c)),
              subtitle: Text('${c.daysWith} days with vs ${c.daysWithout} days without'),
            ),
        ],
      ),
    );
  }

  String _sentence(Correlation c) {
    final cause = c.cause.type == HabitType.boolean ? c.cause.name : '${c.cause.name} goal met';
    if (c.effectIsRate) {
      return 'On days with $cause, you do ${c.effect.name} ${percent(c.withValue)} of the time '
          '(vs ${percent(c.withoutValue)}).';
    }
    final diff = c.withValue - c.withoutValue;
    final h = c.effect;
    final more = diff > 0;
    final amount = switch (h.type) {
      HabitType.time => formatDuration(diff.abs()),
      HabitType.duration || HabitType.computed => formatDuration(diff.abs()),
      _ => formatAggregate(h, diff.abs()),
    };
    if (h.type == HabitType.time) {
      return 'On days with $cause, ${h.name} is $amount ${more ? 'later' : 'earlier'} '
          '(${formatClock(c.withValue)} vs ${formatClock(c.withoutValue)}).';
    }
    return 'On days with $cause, ${h.name} is $amount ${more ? 'higher' : 'lower'} '
        '(${formatAggregate(h, c.withValue)} vs ${formatAggregate(h, c.withoutValue)}).';
  }
}
