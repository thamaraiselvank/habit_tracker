/// Date helpers. All calendar arithmetic is done on UTC midnight values so
/// daylight-saving changes never shift a day.
library;

/// `YYYY-MM-DD` for a calendar day.
String dateKey(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Parses a `YYYY-MM-DD` key into a UTC midnight [DateTime].
DateTime parseKey(String key) {
  final parts = key.split('-');
  return DateTime.utc(int.parse(parts[0]), int.parse(parts[1]), int.parse(parts[2]));
}

/// Calendar day (UTC midnight) of a local [DateTime].
DateTime dayOf(DateTime d) => DateTime.utc(d.year, d.month, d.day);

DateTime addDays(DateTime day, int n) => DateTime.utc(day.year, day.month, day.day + n);

String addDaysKey(String key, int n) => dateKey(addDays(parseKey(key), n));

int daysBetween(DateTime a, DateTime b) => dayOf(b).difference(dayOf(a)).inDays;

/// The logical "today": before [dayStartMinutes] past midnight (e.g. 04:00)
/// it still counts as the previous day, so a 1 AM bedtime is logged for the
/// night it belongs to.
DateTime logicalToday(DateTime now, int dayStartMinutes) {
  final minutes = now.hour * 60 + now.minute;
  final day = dayOf(now);
  return minutes < dayStartMinutes ? addDays(day, -1) : day;
}

/// First day of the week containing [day].
/// [weekStartsOn] is an ISO weekday: 1 = Monday, 7 = Sunday.
DateTime startOfWeek(DateTime day, int weekStartsOn) {
  final diff = (day.weekday - weekStartsOn + 7) % 7;
  return addDays(dayOf(day), -diff);
}

/// An inclusive range of calendar days.
class DateRange {
  DateRange(DateTime start, DateTime end)
      : start = dayOf(start),
        end = dayOf(end) {
    if (this.end.isBefore(this.start)) {
      throw ArgumentError('end before start');
    }
  }

  factory DateRange.lastDays(DateTime today, int n) =>
      DateRange(addDays(today, -(n - 1)), today);

  final DateTime start;
  final DateTime end;

  int get length => daysBetween(start, end) + 1;

  Iterable<DateTime> get days sync* {
    for (var d = start; !d.isAfter(end); d = addDays(d, 1)) {
      yield d;
    }
  }

  Iterable<String> get keys => days.map(dateKey);

  bool contains(DateTime d) => !dayOf(d).isBefore(start) && !dayOf(d).isAfter(end);

  bool containsKey(String key) => contains(parseKey(key));

  /// The range of equal length immediately before this one.
  DateRange previous() => DateRange(addDays(start, -length), addDays(start, -1));

  @override
  bool operator ==(Object other) =>
      other is DateRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => '${dateKey(start)}..${dateKey(end)}';
}
