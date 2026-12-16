# Habit Tracker App — Project Guide

> **Read this file first in every new session.** It holds the plan, the decisions made so far, and
> where we left off. Update the **Progress Tracker** and **Session Log** at the end of each work session.

---

## 1. Vision

A personal **Android mobile app (APK)**, built with **Flutter / Dart**, that replaces the Excel sheet
the user has been using to track habits. It should be:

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
| Sleep Hours | `computed` | = Get up − Sleep Time (handles crossing midnight) |
| No Phone Before 9AM | `boolean` | |
| Exercise | `boolean` | |
| Breathing Exercise | `boolean` | |
| Exercise Timing | `duration` (min) | e.g. 20 |
| Meditation | `duration` (min) | e.g. 2 |
| Walking | `number` (km or min, user chooses unit) | e.g. 5 |
| Reading Book | `number` (pages) | e.g. 6 |
| Skin Care (M) / Skin Care (N) | `boolean` | Morning / Night |
| Brushing Night | `boolean` | |
| No Phone After 10PM | `boolean` | |
| Phone Usage (hr) | `duration` (h:mm) | Lower is better, e.g. target ≤ 3h |
| Tea | `number` (cups) | Lower may be better, e.g. target ≤ 2 |
| With Friends (hr) | `duration` | |
| Login (Work) / Logout (Work) | `time` | |
| Working Hours | `computed` | = Logout − Login |
| Actual Working Hours | `duration` | Entered manually |
| Movies count | `number` | |
| Movies Name | `text` / `list` | Multiple names per day |

These become the **default template** the user can install on first run, then edit freely.

---

## 2. Tech Stack

| Concern | Choice | Why |
|---|---|---|
| Platform | **Flutter (stable 3.50) + Dart 3.14**, target **Android** (APK) | Installed locally with Android Studio + Android SDK |
| UI | **Material 3** (`useMaterial3: true`), dynamic color, light/dark | Clean, native-feeling Android UI |
| State management | **Riverpod** (`flutter_riverpod` + `riverpod_annotation`) | Simple, testable, works well with streams from the DB |
| Local database | **Drift** (SQLite) + `sqlite3_flutter_libs` | Relational queries for insights over date ranges, typed, migrations |
| Navigation | **go_router** with bottom navigation (ShellRoute) | |
| Charts | **fl_chart** | Line/bar charts; heatmap built with custom widgets |
| Dates / formatting | **intl** | |
| Excel / CSV | **excel** + **csv** packages | Import old sheet, export reports |
| Files | **file_picker** (import), **share_plus** + **path_provider** (export/share) | Save to Downloads / share to Drive, WhatsApp, etc. |
| Notifications | **flutter_local_notifications** + **timezone** (Phase 3) | Scheduled reminders |
| Code generation | **build_runner**, **freezed** / **json_serializable** for models | Immutable models, JSON backup |
| Tests | `flutter_test` (unit + widget tests) | Focus on the stats/insights logic |

No backend in Phases 1–2. Everything lives in the on-device SQLite DB; the JSON export is the backup.

**Build commands**
- Run on device/emulator: `flutter run`
- Release APK: `flutter build apk --release` → `build/app/outputs/flutter-apk/app-release.apk`
- Smaller per-CPU APKs: `flutter build apk --split-per-abi`
- Code gen: `dart run build_runner build --delete-conflicting-outputs`
- Tests: `flutter test` · Lint: `flutter analyze`

App id: `com.habittracker.app` (change before any Play Store release).

---

## 3. Core Data Model

Drift tables (simplified Dart pseudocode):

```dart
enum HabitType { boolean, number, duration, time, text, computed }
enum GoalOperator { atLeast, atMost, equals, between }   // >=, <=, ==, between
enum ScheduleKind { daily, weekdays, timesPerWeek }

class Habits extends Table {
  TextColumn  get id => text()();                 // uuid
  TextColumn  get name => text()();               // "Phone Usage"
  IntColumn   get type => intEnum<HabitType>()();
  TextColumn  get unit => text().nullable()();    // "cups", "pages", "km", "min", "h"
  TextColumn  get icon => text().nullable()();    // emoji or Material icon name
  IntColumn   get color => integer().nullable()();
  TextColumn  get categoryId => text().nullable()();
  // Goal: what counts as "success" for a day
  IntColumn   get goalOperator => intEnum<GoalOperator>().nullable()();
  RealColumn  get goalTarget => real().nullable()();     // minutes for duration/time
  RealColumn  get goalTargetMax => real().nullable()();  // for 'between'
  BoolColumn  get invertBoolean => boolean().withDefault(const Constant(false))();
  // Schedule
  IntColumn   get scheduleKind => intEnum<ScheduleKind>()();
  TextColumn  get scheduleDays => text().nullable()();   // "1,2,3,4,5" (Mon=1..Sun=7)
  IntColumn   get timesPerWeek => integer().nullable()();
  // Computed habits: e.g. {"op":"timeDiff","from":"<sleepId>","to":"<wakeId>"}
  TextColumn  get formula => text().nullable()();
  IntColumn   get sortOrder => integer()();
  BoolColumn  get archived => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
}

class Entries extends Table {
  TextColumn get habitId => text()();
  TextColumn get date => text()();        // 'YYYY-MM-DD' logical day
  BoolColumn get boolValue => boolean().nullable()();
  RealColumn get numValue => real().nullable()();   // number, or minutes for time/duration
  TextColumn get textValue => text().nullable()();  // text, or JSON list for list habits
  TextColumn get note => text().nullable()();
  DateTimeColumn get updatedAt => dateTime()();
  @override Set<Column> get primaryKey => {habitId, date};
}

class Categories extends Table { id, name, color, sortOrder }   // Sleep, Health, Morning, Night, Work, Leisure
class DayNotes   extends Table { date (PK), mood (1–5, nullable), note (nullable) }
// Settings kept in a key/value table: dayStartsAt ('04:00'), themeMode, weekStartsOn, reminders (Phase 3)
```

**Key rules**
- One entry per habit per logical day (`habitId + date` primary key).
- `time` values crossing midnight (sleep time) are normalized using `dayStartsAt`.
- Each habit on each day has a status: **success / fail / skipped / notScheduled / empty**.
  All insights are built on this status.
- Computed habits are never stored; they are calculated from their source habits.

---

## 4. Features by Phase

### Phase 1 — Core Tracking (MVP)
Goal: fully replace the Excel sheet for daily logging on the phone.

1. **Project setup**: `flutter create`, packages, Drift DB, Riverpod, go_router, Material 3 theme,
   bottom navigation (Today · History · Insights · Habits · Settings), lints.
2. **Habit management**
   - Create / edit / archive / delete habits
   - All habit types: boolean, number, duration, time, text/list, computed
   - Goal (target + operator), unit, icon, color, category
   - Schedule: daily / specific weekdays / X times per week
   - Drag to reorder; group by category
   - "Install default template" with the Excel columns above
3. **Today screen (daily check-in)**
   - All habits for the day grouped by category, input control per type
     (switch, +/- stepper, time picker, duration picker, chips for list)
   - Swipe or arrows to change day, calendar picker to back-fill missed days
   - Day progress ring (x of y done), optional day note & mood
4. **History view**
   - Spreadsheet-like scrollable grid (days × habits), like the Excel sheet; tap a cell to edit
   - Color-coded cells (success / fail / empty)
5. **Basic stats**
   - Current streak, best streak, completion % per habit (last 7 / 30 days)
6. **Data export / import (v1)**
   - Full JSON backup export + restore
   - CSV export of entries (wide format, same shape as the Excel sheet), shared via Android share sheet
7. **Settings**: theme, day-start time, week start, clear data, app version.
8. **Build a release APK** and install it on the phone.

### Phase 2 — Insights & Excel Integration
Goal: answer "where am I succeeding, where am I lagging, what is breaking?"

1. **Custom date range picker** (presets: this week, last 7/30/90 days, this month, custom)
2. **Consistency dashboard**
   - Per-habit consistency score (% of scheduled days hit) for the range
   - Buckets: **Consistent** (≥ 80%), **Building** (50–79%), **Struggling** (< 50%)
   - **Breaking** detection: habits whose rate dropped vs the previous equal-length period,
     or a streak that was broken recently — show when it broke
3. **Per-habit detail screen**
   - Calendar heatmap, trend line (value over time vs target), streak history
   - Day-of-week pattern ("you miss Exercise mostly on Saturdays")
   - Average / min / max for numeric habits (avg sleep 6.8h, avg phone 4.2h)
4. **Correlations** (simple): e.g. "on days with No Phone After 10PM, you sleep 45 min more"
5. **Excel/CSV import with column mapping**
   - Pick the old `.xlsx`/`.csv`, map each column to a habit (auto-guess by name), preview, import
   - Handles `TRUE/FALSE`, `7:30`, `5:05:00`, decimals
6. **Excel export** of entries + an insights summary sheet for any date range
7. **Overall score**: daily/weekly "life score" across all habits

### Phase 3 — Engagement, Notifications & Backup
Goal: keep the user coming back and motivated.

1. **Reminders / notifications**: per-habit or per-time-of-day reminders
   (e.g. "Night routine at 10 PM"), with quick actions from the notification
2. **Home screen widget**: today's progress + quick check-off (`home_widget` package)
3. **Motivation**
   - Streak milestones & badges (7, 21, 30, 66, 100 days)
   - Daily quote / encouragement message based on performance
   - "Don't break the chain" nudge for at-risk streaks in the evening
4. **Weekly / monthly review**: auto-generated summary (wins, misses, trend, focus for next week)
5. **Smart insight cards** in plain language; optional AI-written review via the Claude API
6. **Auto backup**: scheduled JSON backup to a chosen folder / Google Drive; optional cloud sync later

---

## 5. Folder Structure (planned)

```
lib/
  main.dart
  app/              # App widget, router (go_router), theme
  data/
    db/             # Drift database, tables, migrations, DAOs
    repositories/   # HabitRepository, EntryRepository, SettingsRepository
  domain/
    models/         # Freezed models (Habit, Entry, Goal, Schedule...)
    stats/          # PURE Dart: streaks, status, consistency, trends, correlations (unit tested)
  features/
    today/          # daily check-in screen + per-type input widgets
    history/        # grid view
    habits/         # list, form, templates
    insights/       # dashboard, habit detail, charts
    import_export/  # JSON / CSV / Excel
    settings/
  shared/
    widgets/        # reusable UI pieces
    utils/          # date, time & duration parsing/formatting
test/
  stats/            # tests for domain/stats
android/            # Android project (app id, icons, permissions)
```

---

## 6. Conventions

- Dart null-safety, `flutter_lints` (or `very_good_analysis`); `flutter analyze` must be clean.
- All stats/insights logic is **pure Dart in `lib/domain/stats/`** with unit tests (no Flutter imports).
- Time and duration stored as **minutes (double)**; formatting only in the UI.
- Dates stored as `YYYY-MM-DD` strings (logical day).
- DB schema changes go through Drift `schemaVersion` + migrations — never lose existing user data.
- Every export format must round-trip through import.
- Generated files (`*.g.dart`, `*.freezed.dart`) are created with `build_runner`; never edit them by hand.
- Keep widgets small; screens read state from Riverpod providers, not directly from the DB.

---

## 7. Progress Tracker

### Phase 1 — Core Tracking
- [ ] 1.1 Project setup (Flutter, Drift, Riverpod, router, theme, bottom nav)
- [ ] 1.2 Habit management (CRUD, types, goals, schedule, categories, template)
- [ ] 1.3 Today screen
- [ ] 1.4 History grid view
- [ ] 1.5 Basic stats (streaks, completion %)
- [ ] 1.6 JSON backup/restore + CSV export
- [ ] 1.7 Settings
- [ ] 1.8 Release APK built and installed on phone

### Phase 2 — Insights & Excel
- [ ] 2.1 Date range picker
- [ ] 2.2 Consistency dashboard (consistent / building / struggling / breaking)
- [ ] 2.3 Habit detail screen (heatmap, trends, weekday pattern)
- [ ] 2.4 Correlations
- [ ] 2.5 Excel/CSV import with column mapping
- [ ] 2.6 Excel export + summary sheet
- [ ] 2.7 Overall score

### Phase 3 — Engagement & Backup
- [ ] 3.1 Reminders / notifications
- [ ] 3.2 Home screen widget
- [ ] 3.3 Motivation (milestones, badges, quotes)
- [ ] 3.4 Weekly / monthly review
- [ ] 3.5 Smart insight cards (optional AI)
- [ ] 3.6 Auto backup / optional cloud sync

---

## 8. Open Questions (to confirm with user)

- Android only, or should iOS be kept possible later? (Flutter supports both; plan targets Android.)
- Should the "Movies" columns become a generic **list/text** habit, or a dedicated "Media log"?
- Default goals for numeric habits (e.g. Phone ≤ 3h, Tea ≤ 2, Sleep ≥ 7h)?
- Test on a physical phone (USB debugging) or the Android Studio emulator?

---

## 9. Session Log

| Date | What was done | Next step |
|---|---|---|
| 2026-12-16 | Created CLAUDE.md with plan, data model, and phases. | Review plan with user. |
| 2026-12-16 | Switched platform from web to **Flutter/Dart Android app (APK)**; rewrote stack, data model (Drift), folder structure. Verified Flutter 3.50 / Dart 3.14 and Android SDK are installed. | Start Phase 1.1 (project setup). |
