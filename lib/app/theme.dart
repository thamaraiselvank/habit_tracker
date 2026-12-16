import 'package:flutter/material.dart';

import '../domain/stats/stats_engine.dart';

const seedColor = Color(0xFF3F7D6E);

ThemeData buildTheme(Brightness brightness) {
  final scheme = ColorScheme.fromSeed(seedColor: seedColor, brightness: brightness);
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    visualDensity: VisualDensity.standard,
    appBarTheme: AppBarTheme(
      centerTitle: false,
      backgroundColor: scheme.surface,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: scheme.onSurface),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    listTileTheme: const ListTileThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder()),
    chipTheme: const ChipThemeData(showCheckmark: false),
  );
}

/// Colors that carry meaning across the app (same in light & dark).
abstract final class StatusColors {
  static const success = Color(0xFF2E9E5B);
  static const fail = Color(0xFFE5484D);
  static const warning = Color(0xFFF5A524);
  static const building = Color(0xFF3B82F6);
  static const neutral = Color(0xFF9CA3AF);

  static Color forStatus(DayStatus s, ColorScheme scheme) => switch (s) {
    DayStatus.success => success,
    DayStatus.fail => fail,
    DayStatus.missed => fail.withValues(alpha: 0.55),
    DayStatus.pending => scheme.outlineVariant,
    DayStatus.skipped => neutral,
    DayStatus.notScheduled => Colors.transparent,
    DayStatus.optional => scheme.outlineVariant.withValues(alpha: 0.4),
    DayStatus.trackOnly => scheme.primary.withValues(alpha: 0.35),
  };

  static Color forBucket(ConsistencyBucket b) => switch (b) {
    ConsistencyBucket.consistent => success,
    ConsistencyBucket.building => building,
    ConsistencyBucket.struggling => fail,
    ConsistencyBucket.noData => neutral,
  };

  /// Green ↔ red scale for a 0…1 rate.
  static Color forRate(double? rate) {
    if (rate == null) return neutral;
    if (rate >= 0.8) return success;
    if (rate >= 0.5) return warning;
    return fail;
  }
}

/// Palette offered when choosing a habit / category color.
const habitPalette = <int>[
  0xFF5C6BC0,
  0xFF42A5F5,
  0xFF26A69A,
  0xFF66BB6A,
  0xFF9CCC65,
  0xFFFFCA28,
  0xFFFFA726,
  0xFFFF7043,
  0xFFEF5350,
  0xFFEC407A,
  0xFFAB47BC,
  0xFF7E57C2,
  0xFF8D6E63,
  0xFF78909C,
];
