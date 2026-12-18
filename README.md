<p align="center">
  <img src="docs/icon.png" width="96" alt="Habit Tracker icon">
</p>

<h1 align="center">Habit Tracker</h1>

<p align="center">
  A flexible, private habit tracker for Android, built with Flutter.<br>
  Log any kind of habit in seconds, then see where you are consistent, where you are slipping, and why.
</p>

---

## Why

This app started as an Excel sheet with one row per day and columns like *Sleep Time*, *Exercise*,
*Phone Usage (hr)*, *Tea*, *Reading Book* and *Movies Name*. The sheet was flexible, but logging
on a phone was clumsy and it never told you which habits were holding up and which were falling
apart.

Habit Tracker keeps that flexibility. Every habit can record whatever value suits it, and the app
turns those values into insights.

## Features

### Track anything
| Habit type | Example | How you log it |
|---|---|---|
| **Yes / No** | Exercise, No phone after 10 PM | One tap |
| **Number** | Tea (cups), Reading (pages), Walking (km) | − / + buttons |
| **Duration** | Phone usage, Meditation | Hours and minutes |
| **Time of day** | Sleep time, Get-up time, Work login | Time picker or "Now" |
| **Text** | Movies watched | Free text |
| **Calculated** | Sleep hours = get-up − sleep time | Automatic |

- **Goals:** *at least*, *at most*, *exactly* or *between*. For example: phone ≤ 3h, sleep ≥ 7h,
  bed by 23:30.
- **Schedules:** every day, specific weekdays, or *N times per week*.
- **Tracking only:** some habits just record values (movies watched, work login) and never count
  as a success or failure.
- **Late nights count correctly:** a 1 AM bedtime belongs to the night before. The time a new day
  starts is configurable (04:00 by default).
- **Skip a day:** mark a day as skipped (when you're sick or travelling). Skipped days don't break
  your streak.
- **Starter set:** one tap adds the habits from the original Excel sheet.

### Daily check-in
- Habits grouped by category (Morning, Health, Night, Work…), each with a quick control.
- A progress ring and an encouraging message for the day.
- Swipe between days to fill in ones you missed.
- Mood and a note for the whole day.

### History
Three views of any month, with no sideways scrolling except in the table:
- **Calendar:** a ring on each day shows how much of the plan you did (solid green = perfect day).
  Above it, the month's score, perfect days, days logged and best run of perfect days. Tap a day to
  see every habit's value for that day, and tap a habit to edit it.
- **Habits:** one card per habit with a strip of the month's days, its success rate and streak.
- **Table:** the spreadsheet layout, one row per day and one column per habit.

### Insights
For **any date range** (last 7/30/90 days, this week or month, last month, this year or custom dates):
- An **overall score** compared with the previous period, with a chart of your daily score.
- **Your days:** perfect days, days logged, how many days were perfect / 75%+ / 50–74% / below 50%,
  and a day-by-day heat map. A **week-by-week** bar chart shows the trend.
- Each habit grouped as **Consistent** (≥ 80%), **Building** (50–79%) or **Struggling** (< 50%),
  with how much it changed.
- **Slipping:** habits whose rate dropped by 20 points or more, or whose streak broke in the last week.
- **Highlights** in plain language: your most consistent habit, what needs attention, your biggest
  improvement, your longest streak, your toughest weekday.
- **Connections** between habits, for example *"On days with No Phone After 10PM, Sleep Hours is
  40m higher"*.
- **Tracked values** (habits set to *Tracking only*) with their average, range and a small trend line.
- **Habit detail:** a trend chart with the goal line, a calendar heat map, a weekday pattern,
  current and best streak, averages and your notes.

### Your data, portable
- **JSON backup and restore**, shared or saved anywhere (Drive, email, Downloads).
- **Import Excel / CSV:** dates are detected automatically and columns are matched to your habits
  by name. You can review every mapping before importing. Sheets without a date column are
  supported too: the rows are treated as consecutive days.
- **Export to Excel:** an *Entries* sheet (one row per day) and a *Summary* sheet (consistency,
  streaks and averages for the period). **CSV export** is also available.
- Everything stays on your phone. There's no account, server or tracking.

## Install on your phone

1. Download `app-release.apk` (from the latest release, or build it yourself as shown below).
2. Copy it to your phone and open it. Android will ask you to allow installing from this source.
3. To bring in your old sheet, go to **Settings → Backup, import & export → Import from Excel / CSV**.

> **Updating from 1.0.0:** version 1.0.0 was signed with a debug key and later versions use the
> release key, so Android won't install the new one over it. Make a JSON backup first
> (**Settings → Backup, import & export**), uninstall the old app, install the new APK, then restore.
> Later updates install over the top as usual.

### Release signing

Release builds are signed with the key described by a `key.properties` file (never committed):

```properties
storeFile=C:/path/to/habit-tracker-release.jks
storePassword=…
keyAlias=habittracker
keyPassword=…
```

Gradle looks for it in this order: the path in the `HABIT_TRACKER_KEY_PROPERTIES` environment
variable, `android/key.properties`, then `<user home>/habit-tracker-keys/key.properties`. Without
one, release builds fall back to the debug key. Keep a backup of the keystore and its password:
without them you can't publish an update that installs over the existing app.

## Build from source

Requirements: Flutter 3.50+ (Dart 3.14+) and the Android SDK, through Android Studio.

```bash
flutter pub get
flutter run                  # on a connected phone or emulator
flutter test                 # unit, database and widget tests
flutter analyze
flutter build apk --release  # → build/app/outputs/flutter-apk/app-release.apk
```

## Project structure

```
lib/
  main.dart              # opens the database, loads data, starts the app
  app/                   # MaterialApp, theme, bottom navigation
  domain/                # pure Dart, no Flutter dependencies
    models/              # Habit, Entry, Category, DayNote
    stats/               # StatsEngine: status, streaks, consistency, breaking, correlations
    templates/           # starter habits from the Excel sheet
    utils/               # dates, value parsing and formatting
  data/                  # SQLite (sqflite), JSON backup, Excel export, import planner
  state/                 # Riverpod providers: app data, settings, today, insights range
  features/
    today/               # daily check-in
    entries/             # value editor sheet
    history/             # calendar, habit strips, table
    habits/              # habit list, form, categories
    insights/            # dashboard, habit detail, charts, range picker
    data/                # backup / import / export screens
    settings/
  shared/                # reusable widgets
test/                    # stats, parsing, database, import/export and widget tests
```

## Roadmap

- **Phase 1: core tracking** ✅
- **Phase 2: insights, plus Excel import and export** ✅
- **Phase 3: engagement**
  - reminders and notifications
  - a home-screen widget
  - streak milestones and badges
  - a weekly review
  - optional AI-written insights
  - automatic backup

See [CLAUDE.md](CLAUDE.md) for the detailed plan and progress log.
