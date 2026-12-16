import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppSettings {
  const AppSettings({this.themeMode = ThemeMode.system, this.dayStartMinutes = 240, this.weekStartsOn = 1});

  final ThemeMode themeMode;

  /// Minutes after midnight when a new logical day begins (default 04:00).
  final int dayStartMinutes;

  /// ISO weekday the week starts on: 1 = Monday, 7 = Sunday.
  final int weekStartsOn;

  AppSettings copyWith({ThemeMode? themeMode, int? dayStartMinutes, int? weekStartsOn}) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    dayStartMinutes: dayStartMinutes ?? this.dayStartMinutes,
    weekStartsOn: weekStartsOn ?? this.weekStartsOn,
  );

  Map<String, Object?> toJson() => {
    'themeMode': themeMode.name,
    'dayStartMinutes': dayStartMinutes,
    'weekStartsOn': weekStartsOn,
  };

  factory AppSettings.fromJson(Map<String, Object?> json) => AppSettings(
    themeMode: ThemeMode.values.asNameMap()[json['themeMode']] ?? ThemeMode.system,
    dayStartMinutes: (json['dayStartMinutes'] as num?)?.toInt() ?? 240,
    weekStartsOn: (json['weekStartsOn'] as num?)?.toInt() ?? 1,
  );
}

/// Overridden in `main()` with the loaded instance.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('override in main'));

class SettingsNotifier extends Notifier<AppSettings> {
  static const _theme = 'themeMode', _dayStart = 'dayStartMinutes', _weekStart = 'weekStartsOn';

  SharedPreferences get _prefs => ref.read(sharedPreferencesProvider);

  @override
  AppSettings build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return AppSettings.fromJson({
      'themeMode': prefs.getString(_theme),
      'dayStartMinutes': prefs.getInt(_dayStart),
      'weekStartsOn': prefs.getInt(_weekStart),
    });
  }

  Future<void> update(AppSettings s) async {
    state = s;
    await _prefs.setString(_theme, s.themeMode.name);
    await _prefs.setInt(_dayStart, s.dayStartMinutes);
    await _prefs.setInt(_weekStart, s.weekStartsOn);
  }
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);
