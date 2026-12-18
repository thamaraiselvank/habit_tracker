# Habit Tracker App — Project Guide

> **Read this file first in every new session.** It holds the plan, the decisions made so far, and
> where we left off. Update the **Progress Tracker** and **Session Log** at the end of each work session.

- Repo: https://github.com/thamaraiselvank/habit_tracker (branch `main`)
- Commit style: Conventional Commits (`feat(scope): …`, `fix: …`, `docs: …`), one commit per feature,
  push after each feature or phase.
- User-facing overview: [README.md](README.md)

---

## 1. Vision

A personal **Android app (APK)**, built with **Flutter / Dart**, that replaces the Excel sheet the
user has been using to track habits. It should be:

- **Flexible**: track any kind of habit (yes/no, time of day, duration, count, text), not just checkboxes.
- **Fast to log**: filling in a day should take under a minute on the phone.
- **Insightful**: for any custom date range, show which habits are consistent, which are slipping,
  and what is breaking (and when).
- **Portable**: full export/import (JSON backup, CSV, Excel), including importing the old Excel sheet.
- **Motivating**: streaks, milestones, reminder notifications, and a weekly review.
- **Simple & clean UI**: Material 3, light/dark theme, no clutter.
- **Offline & private**: all data stored on the phone; no account or server needed.

### Original Excel columns (source of truth for habit types)

| Column | Habit type | Notes |
|---|---|---|
| Sleep Time | `time` | Often after midnight (e.g. `0:00`). Belongs to the *previous* logical day. |
| Get up Time | `time` | |
| Sleep Hours | `computed` | = Get up − Sleep Time (wraps past midnight) |
| No Phone Before 9AM, Exercise, Breathing Exercise | `boolean` | |
| Exercise Timing, Meditation | `duration` (unit `min`) | e.g. 20 |
| Walking | `number` (km) | e.g. 5 |
| Reading Book | `number` (pages) | e.g. 6 |
| Skin Care (M) / Skin Care (N), Brushing Night, No Phone After 10PM | `boolean` | |
| Phone Usage (hr) | `duration` (unit `h`) | Goal ≤ 3h |
| Tea | `number` (cups) | Goal ≤ 2 |
| With Friends (hr) | `duration` (unit `h`) | tracking only |
| Login (Work) / Logout (Work) | `time` | weekdays, tracking only |
| Working Hours | `computed` | = Logout − Login |
| Actual Working Hours | `duration` (unit `h`) | tracking only |
| Movies count / Movies Name | `number` / `text` | tracking only |

These are the **starter habits** (`lib/domain/templates/default_template.dart`), installable in one
tap and editable afterwards. Default goals are guesses — the user can change them in the habit form.

---

## 2. Tech Stack (as built)

| Concern | Choice | Notes |
|---|---|---|
| Platform | **Flutter 3.50 + Dart 3.14**, target **Android** | Flutter SDK at `C:\src\flutter`, Android SDK installed |
| UI | **Material 3**, seed color `#3F7D6E`, light/dark/system | `lib/app/theme.dart` |
| Material import | `package:flutter/material.dart` | Flutter 3.47+ deprecates it for `package:material_ui`, but fl_chart, file_picker etc. still use flutter/material, so we stay on it; `deprecated_member_use` is silenced in `analysis_options.yaml`. Revisit when dependencies migrate. |
| State | **flutter_riverpod 3** (plain `Notifier`s, no codegen) | |
| Storage | **sqflite** (SQLite), hand-written mapping | Chosen over Drift to avoid build_runner/codegen on this new SDK |
| Navigation | `Navigator` + bottom `NavigationBar` with `IndexedStack` | go_router was dropped (not needed) |
| Charts | **fl_chart 1.3** | `SideTitleWidget(meta: …)` API |
| Excel / CSV | **excel 4** (import `as xl` — it exports its own `TextSpan`), **csv 8** (`Csv()` class) | |
| Files | **file_picker 13** (static `FilePicker.pickFiles/saveFile`), **share_plus 13** (`SharePlus.instance.share(ShareParams)`), path_provider | |
| Other | intl, uuid, shared_preferences | |
| Tests | flutter_test, **sqflite_common_ffi** (in-memory DB in tests) | |
| Phase 3 (planned) | flutter_local_notifications + timezone, home_widget | |

**Commands**
- Run: `flutter run` · Tests: `flutter test` · Lint: `flutter analyze` (must be clean)
- Format: `dart format -l 120 lib test`
- Release APK: `flutter build apk --release` → `build/app/outputs/flutter-apk/app-release.apk`
- **Release signing:** `android/app/build.gradle.kts` reads `key.properties` from
  `$HABIT_TRACKER_KEY_PROPERTIES`, `android/key.properties`, or `~/habit-tracker-keys/key.properties`
  (on the user's PC: `C:\Users\User\habit-tracker-keys\`, keystore `habit-tracker-release.jks`,
  alias `habittracker`, cert SHA-256 `FC:EF:22:9F:…:85:7A`). Falls back to the debug key if missing.
  Never commit the keystore or passwords. Bump `version:` in `pubspec.yaml` for every APK you hand out.
  Verify with `apksigner verify --print-certs` (keytool can't read v2-only signatures).

App id: `com.habittracker.habit_tracker`, label "Habit Tracker", version in `pubspec.yaml`.
Launcher icon generated with Pillow (green rounded square + check ring); source preview in `docs/icon.png`.

---

## 3. Architecture & Data Model

```
lib/
  main.dart            open DB → AppData.load → ProviderScope overrides → HabitTrackerApp
  app/                 app.dart (MaterialApp, HomeShell with 5 tabs), theme.dart (StatusColors, palette)
  domain/              PURE DART (no Flutter) — unit tested
    models/            habit.dart (Habit, HabitType, Goal, Schedule, ComputedFormula), entry.dart, category.dart (+DayNote)
    stats/             stats_engine.dart — the brain (see below)
    templates/         default_template.dart
    utils/             dates.dart (DateRange, logicalToday, keys), values.dart (parse/format)
  data/                app_database.dart (sqflite + migrations), backup.dart (JSON), table_export.dart,
                       excel_export.dart, import/sheet_reader.dart, import/import_plan.dart
  state/               app_state.dart (AppData + AppDataNotifier, todayProvider, statsEngineProvider,
                       insightsRangeProvider/RangePreset), settings.dart
  features/            today/, entries/ (EntrySheet editor), history/ (calendar · habit strips · table),
                       habits/, insights/ (charts.dart: TrendChart, WeekdayChart, WeeklyScoreChart,
                       HabitHeatmap, ScoreHeatmap, Sparkline, DayQualityBar), data/, settings/
  shared/widgets.dart  HabitAvatar, ProgressRing, EmptyState, SectionHeader, StatPill, confirm(), showSnack()
test/                  stats/, data/ (database, import/export), widget/ (app smoke test)
```

**State flow:** all data is loaded into memory at start-up (`AppData`: habits, categories,
`entries[habitId][date]`, dayNotes). `AppDataNotifier` writes to SQLite then updates memory and
bumps `revision`. `statsEngineProvider` builds a fresh `StatsEngine` on every change (it caches
statuses internally per instance).

**Storage:** tables `habits` (goal/schedule/formula stored as JSON text), `categories`,
`entries` (PK habit_id+date; `bool_value`/`num_value`/`text_value`, `skipped`, `note`;
FK cascade on habit delete), `day_notes`. Schema changes → bump `AppDatabase.schemaVersion` and add
a step to `_migrate`; never drop user data.

**Value conventions:** time and duration are **minutes (double)**; dates are `YYYY-MM-DD` strings
(logical day); date math uses UTC-midnight `DateTime`s (`lib/domain/utils/dates.dart`).

**StatsEngine rules**
- Day status: `success / fail / missed / pending / skipped / notScheduled / optional / trackOnly`.
- Tracking starts at min(habit created, first entry). Days before that or in the future are `notScheduled`.
- Time values before `dayStartMinutes` (default 04:00) are normalized +24h for goals and averages
  (00:30 bedtime fails "by 23:30").
- Goal-less numeric habits succeed when value > 0 (time: when logged). Text: when non-empty.
- Times-per-week: a day is `success` or `optional`; rates are per week with prorated partial weeks;
  the current week only counts once met; streaks are in weeks.
- Consistency buckets: ≥ 80% Consistent, 50–79% Building, < 50% Struggling.
- Breaking: rate dropped ≥ 20 pts vs previous equal-length period (previous ≥ 50%), or a streak
  ≥ 4 broke within the last 7 days of the range.
- Correlations: cause = yes/no (or goal met) days vs not; effect = numeric mean difference
  (|d| ≥ 0.5 sd) or yes/no rate difference (≥ 25 pts); min 3 days each side.
- Overall score = successes ÷ (success + fail + missed) across scored habits.
- `periodSummary(range)`: days logged, perfect (100%) / good (75–99%) / fair (50–74%) / low days,
  best run of perfect days (future days excluded). `weeklyScores(range)`: per week, clipped to range.
- **Tracking only** (`trackOnly`): value is recorded but never success/fail; excluded from scores,
  streaks and buckets; shown under "Tracked values" (averages, sparklines).

**Import:** `readSheets` (xlsx/csv → `ParsedSheet`), `guessMappings` (date column, name matching via
`normalizeName` + prefix tolerance, computed columns ignored, type inference), `buildImport`
(dates from column or consecutive days from a start date; new non-boolean habits are tracking-only).
Exports must round-trip through import (tested).

---

## 4. Features by Phase

### Phase 1 — Core Tracking ✅
Habit management (all types, goals, schedules, categories, archive, reorder, starter template),
Today check-in (quick controls, entry sheet, skip, notes, mood, day navigation), History grid,
basic stats (streaks, completion %), JSON backup/restore, CSV export, Settings, release APK.

### Phase 2 — Insights & Excel ✅
Date range picker (presets + custom), consistency dashboard (overall score + chart, buckets,
slipping, highlights, weekday chart, connections, tracked averages), habit detail (trend with goal
line, heat map, weekday pattern + hint, breakdown, notes), Excel/CSV import with column mapping,
Excel export with summary sheet.

### Phase 2.5 — UI feedback round ✅
History redesign (calendar + habit strips + table), more Insights charts, clearer "Tracking only"
wording, production signing key, v1.1.0.

### Phase 3 — Engagement, Notifications & Backup (next)
1. **Reminders / notifications**: per-habit or per-time-of-day reminders (e.g. "Night routine at
   10 PM") with `flutter_local_notifications` (needs Android 13 notification permission + exact alarm handling)
2. **Home screen widget**: today's progress + quick check-off (`home_widget`)
3. **Motivation**: streak milestones & badges (7, 21, 30, 66, 100 days), celebration on perfect
   days, daily quote, evening "don't break the chain" nudge
4. **Weekly / monthly review** screen/notification: wins, misses, trend, focus for next week
5. **Smart insight cards**: optional AI-written review via the Claude API (user's own key)
6. **Auto backup**: scheduled JSON backup to a chosen folder / Google Drive

---

## 5. Conventions

- `flutter analyze` clean and `flutter test` green before every commit.
- Stats/insights logic stays pure Dart in `lib/domain/` with tests; UI reads state via Riverpod.
- Keep the Excel round-trip working (`test/data/import_test.dart` uses the user's real header row).
- Never edit generated files; there is no codegen at the moment.
- Commit per feature with Conventional Commit messages; end commit messages with the
  `Co-Authored-By` line given in the session; push to `main`.

---

## 6. Progress Tracker

### Phase 1 — Core Tracking
- [x] 1.1 Project setup (Flutter, sqflite, Riverpod, theme, bottom nav)
- [x] 1.2 Habit management (CRUD, types, goals, schedule, categories, template)
- [x] 1.3 Today screen
- [x] 1.4 History grid view
- [x] 1.5 Basic stats (streaks, completion %)
- [x] 1.6 JSON backup/restore + CSV export
- [x] 1.7 Settings
- [x] 1.8 Release APK built (install on phone: pending user test)

### Phase 2 — Insights & Excel
- [x] 2.1 Date range picker
- [x] 2.2 Consistency dashboard (consistent / building / struggling / slipping)
- [x] 2.3 Habit detail screen (heatmap, trends, weekday pattern)
- [x] 2.4 Correlations
- [x] 2.5 Excel/CSV import with column mapping
- [x] 2.6 Excel export + summary sheet
- [x] 2.7 Overall score
- [x] 2.8 History redesign + extra Insights charts (user feedback, v1.1.0)
- [x] 2.9 Production signing key

### Phase 3 — Engagement & Backup
- [ ] 3.1 Reminders / notifications
- [ ] 3.2 Home screen widget
- [ ] 3.3 Motivation (milestones, badges, quotes)
- [ ] 3.4 Weekly / monthly review
- [ ] 3.5 Smart insight cards (optional AI)
- [ ] 3.6 Auto backup / optional cloud sync

---

## 7. Open Questions / Feedback to collect

- User testing on the phone: anything confusing on the Today screen (yes/no tap cycles
  empty → done → not done → empty)? Today screen: user is happy with it (2026-12-18).
- User asked for reminders ("have you done X?") and a home screen widget or shortcut → Phase 3.1/3.2.
  Need: which habits get reminders and at what times; evening "how was your day" nudge time.
- Are the starter goals right (Phone ≤ 3h, Tea ≤ 2, Sleep ≥ 7h, bed by 23:30, up by 07:30,
  Exercise ≥ 20 min, Meditation ≥ 5 min, Walking ≥ 3 km, Reading ≥ 10 pages)?
- Import of the real Excel file: does it have a date column? (If not, rows are consecutive days.)
- Phase 3 priorities: which reminders, and which time of day for the review?

---

## 8. Session Log

| Date | What was done | Next step |
|---|---|---|
| 2026-12-16 | Created CLAUDE.md with plan, data model, and phases. | Review plan with user. |
| 2026-12-16 | Switched platform from web to **Flutter/Dart Android app (APK)**. | Start Phase 1. |
| 2026-12-16 | Built **Phase 1 and Phase 2** end to end; 30 tests (engine, parsing, DB, import/export round trip, widget smoke test); README; launcher icon; release APK built; all pushed to GitHub. Swapped Drift→sqflite and dropped go_router/freezed (see §2). | User installs the APK and gives feedback; then Phase 3 (notifications first). |
| 2026-12-18 | User feedback: History grid needed sideways scrolling → rebuilt as calendar / habit strips / table; added Insights days card, heat map, weekly chart, sparklines; clarified Tracking only; created production key in `C:\Users\User\habit-tracker-keys\`; v1.1.0 APK. 34 tests. | User installs v1.1.0 (backup → uninstall 1.0.0 → install → restore); then Phase 3.1 reminders + 3.2 widget/shortcuts. |
