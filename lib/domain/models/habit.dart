import 'dart:convert';

/// The kind of value a habit records each day.
enum HabitType {
  /// Yes / no (e.g. "Exercise").
  boolean,

  /// A plain number with a unit (e.g. "Tea" in cups, "Reading" in pages).
  number,

  /// A length of time, stored as minutes (e.g. "Phone usage").
  duration,

  /// A time of day, stored as minutes since midnight (e.g. "Sleep time").
  time,

  /// Free text (e.g. "Movies watched").
  text,

  /// Calculated from two other habits (e.g. "Sleep hours" = wake − sleep).
  computed;

  String get label => switch (this) {
        HabitType.boolean => 'Yes / No',
        HabitType.number => 'Number',
        HabitType.duration => 'Duration',
        HabitType.time => 'Time of day',
        HabitType.text => 'Text',
        HabitType.computed => 'Calculated',
      };

  /// Whether values of this type are numeric (and can be charted / averaged).
  bool get isNumeric =>
      this == HabitType.number ||
      this == HabitType.duration ||
      this == HabitType.time ||
      this == HabitType.computed;
}

/// How a day's value is compared with the habit's target.
enum GoalOperator {
  atLeast,
  atMost,
  equals,
  between;

  String get symbol => switch (this) {
        GoalOperator.atLeast => '≥',
        GoalOperator.atMost => '≤',
        GoalOperator.equals => '=',
        GoalOperator.between => 'between',
      };

  String get label => switch (this) {
        GoalOperator.atLeast => 'At least',
        GoalOperator.atMost => 'At most',
        GoalOperator.equals => 'Exactly',
        GoalOperator.between => 'Between',
      };
}

enum ScheduleKind {
  daily,
  weekdays,
  timesPerWeek;

  String get label => switch (this) {
        ScheduleKind.daily => 'Every day',
        ScheduleKind.weekdays => 'Specific days',
        ScheduleKind.timesPerWeek => 'Times per week',
      };
}

/// What counts as success for a numeric / time / duration habit.
class Goal {
  const Goal({required this.operator, required this.target, this.targetMax});

  final GoalOperator operator;

  /// Minutes for duration / time habits, raw number otherwise.
  final double target;

  /// Upper bound when [operator] is [GoalOperator.between].
  final double? targetMax;

  bool isMet(double value) => switch (operator) {
        GoalOperator.atLeast => value >= target,
        GoalOperator.atMost => value <= target,
        GoalOperator.equals => (value - target).abs() < 1e-9,
        GoalOperator.between => value >= target && value <= (targetMax ?? target),
      };

  Map<String, Object?> toJson() => {
        'operator': operator.name,
        'target': target,
        'targetMax': targetMax,
      };

  factory Goal.fromJson(Map<String, Object?> json) => Goal(
        operator: GoalOperator.values.byName(json['operator'] as String),
        target: (json['target'] as num).toDouble(),
        targetMax: (json['targetMax'] as num?)?.toDouble(),
      );

  @override
  bool operator ==(Object other) =>
      other is Goal &&
      other.operator == operator &&
      other.target == target &&
      other.targetMax == targetMax;

  @override
  int get hashCode => Object.hash(operator, target, targetMax);
}

/// Which days a habit is expected.
class Schedule {
  const Schedule.daily()
      : kind = ScheduleKind.daily,
        days = const [],
        timesPerWeek = 0;

  /// [days] uses ISO weekdays: Monday = 1 … Sunday = 7.
  const Schedule.weekdays(this.days)
      : kind = ScheduleKind.weekdays,
        timesPerWeek = 0;

  const Schedule.timesPerWeek(this.timesPerWeek)
      : kind = ScheduleKind.timesPerWeek,
        days = const [];

  final ScheduleKind kind;
  final List<int> days;
  final int timesPerWeek;

  /// Whether the habit is expected on a day with this ISO weekday.
  /// Times-per-week habits are possible on every day.
  bool includesWeekday(int weekday) =>
      kind != ScheduleKind.weekdays || days.contains(weekday);

  String describe() {
    switch (kind) {
      case ScheduleKind.daily:
        return 'Every day';
      case ScheduleKind.timesPerWeek:
        return '$timesPerWeek× per week';
      case ScheduleKind.weekdays:
        const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        final sorted = [...days]..sort();
        if (sorted.length == 5 && sorted.every((d) => d <= 5)) return 'Weekdays';
        if (sorted.length == 2 && sorted.contains(6) && sorted.contains(7)) {
          return 'Weekends';
        }
        return sorted.map((d) => names[d - 1]).join(', ');
    }
  }

  Map<String, Object?> toJson() => {
        'kind': kind.name,
        'days': days,
        'timesPerWeek': timesPerWeek,
      };

  factory Schedule.fromJson(Map<String, Object?> json) {
    final kind = ScheduleKind.values.byName(json['kind'] as String);
    return switch (kind) {
      ScheduleKind.daily => const Schedule.daily(),
      ScheduleKind.weekdays => Schedule.weekdays(
          ((json['days'] as List?) ?? const []).map((e) => (e as num).toInt()).toList()),
      ScheduleKind.timesPerWeek =>
        Schedule.timesPerWeek((json['timesPerWeek'] as num?)?.toInt() ?? 1),
    };
  }
}

/// Formula for a [HabitType.computed] habit.
///
/// Currently one operation: the time between two time-of-day habits,
/// wrapping past midnight (sleep 23:30 → wake 07:00 = 7h 30m).
class ComputedFormula {
  const ComputedFormula({required this.fromHabitId, required this.toHabitId});

  final String fromHabitId;
  final String toHabitId;

  Map<String, Object?> toJson() =>
      {'op': 'timeDiff', 'from': fromHabitId, 'to': toHabitId};

  factory ComputedFormula.fromJson(Map<String, Object?> json) => ComputedFormula(
        fromHabitId: json['from'] as String,
        toHabitId: json['to'] as String,
      );
}

class Habit {
  const Habit({
    required this.id,
    required this.name,
    required this.type,
    this.unit,
    this.icon,
    this.color,
    this.categoryId,
    this.goal,
    this.schedule = const Schedule.daily(),
    this.formula,
    this.trackOnly = false,
    this.sortOrder = 0,
    this.archived = false,
    required this.createdAt,
  });

  final String id;
  final String name;
  final HabitType type;

  /// For number habits: display unit ("cups", "pages").
  /// For duration habits: 'min' or 'h' — the unit plain numbers are entered in.
  final String? unit;

  /// An emoji.
  final String? icon;

  /// ARGB color value.
  final int? color;
  final String? categoryId;
  final Goal? goal;
  final Schedule schedule;
  final ComputedFormula? formula;

  /// Track values only: never counted as success / failure in insights.
  final bool trackOnly;
  final int sortOrder;
  final bool archived;
  final DateTime createdAt;

  Habit copyWith({
    String? name,
    HabitType? type,
    String? unit,
    bool clearUnit = false,
    String? icon,
    bool clearIcon = false,
    int? color,
    String? categoryId,
    bool clearCategory = false,
    Goal? goal,
    bool clearGoal = false,
    Schedule? schedule,
    ComputedFormula? formula,
    bool clearFormula = false,
    bool? trackOnly,
    int? sortOrder,
    bool? archived,
    DateTime? createdAt,
  }) =>
      Habit(
        id: id,
        name: name ?? this.name,
        type: type ?? this.type,
        unit: clearUnit ? null : (unit ?? this.unit),
        icon: clearIcon ? null : (icon ?? this.icon),
        color: color ?? this.color,
        categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
        goal: clearGoal ? null : (goal ?? this.goal),
        schedule: schedule ?? this.schedule,
        formula: clearFormula ? null : (formula ?? this.formula),
        trackOnly: trackOnly ?? this.trackOnly,
        sortOrder: sortOrder ?? this.sortOrder,
        archived: archived ?? this.archived,
        createdAt: createdAt ?? this.createdAt,
      );

  /// Whether this habit takes part in success / failure insights.
  bool get isScored => !trackOnly;

  Map<String, Object?> toJson() => {
        'id': id,
        'name': name,
        'type': type.name,
        'unit': unit,
        'icon': icon,
        'color': color,
        'categoryId': categoryId,
        'goal': goal?.toJson(),
        'schedule': schedule.toJson(),
        'formula': formula?.toJson(),
        'trackOnly': trackOnly,
        'sortOrder': sortOrder,
        'archived': archived,
        'createdAt': createdAt.toIso8601String(),
      };

  factory Habit.fromJson(Map<String, Object?> json) => Habit(
        id: json['id'] as String,
        name: json['name'] as String,
        type: HabitType.values.byName(json['type'] as String),
        unit: json['unit'] as String?,
        icon: json['icon'] as String?,
        color: (json['color'] as num?)?.toInt(),
        categoryId: json['categoryId'] as String?,
        goal: json['goal'] == null
            ? null
            : Goal.fromJson((json['goal'] as Map).cast<String, Object?>()),
        schedule: json['schedule'] == null
            ? const Schedule.daily()
            : Schedule.fromJson((json['schedule'] as Map).cast<String, Object?>()),
        formula: json['formula'] == null
            ? null
            : ComputedFormula.fromJson((json['formula'] as Map).cast<String, Object?>()),
        trackOnly: json['trackOnly'] as bool? ?? false,
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
        archived: json['archived'] as bool? ?? false,
        createdAt: DateTime.parse(json['createdAt'] as String),
      );

  /// Row for the SQLite `habits` table.
  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'type': type.name,
        'unit': unit,
        'icon': icon,
        'color': color,
        'category_id': categoryId,
        'goal': goal == null ? null : jsonEncode(goal!.toJson()),
        'schedule': jsonEncode(schedule.toJson()),
        'formula': formula == null ? null : jsonEncode(formula!.toJson()),
        'track_only': trackOnly ? 1 : 0,
        'sort_order': sortOrder,
        'archived': archived ? 1 : 0,
        'created_at': createdAt.toIso8601String(),
      };

  factory Habit.fromRow(Map<String, Object?> row) => Habit(
        id: row['id'] as String,
        name: row['name'] as String,
        type: HabitType.values.byName(row['type'] as String),
        unit: row['unit'] as String?,
        icon: row['icon'] as String?,
        color: row['color'] as int?,
        categoryId: row['category_id'] as String?,
        goal: row['goal'] == null
            ? null
            : Goal.fromJson((jsonDecode(row['goal'] as String) as Map).cast<String, Object?>()),
        schedule: Schedule.fromJson(
            (jsonDecode(row['schedule'] as String) as Map).cast<String, Object?>()),
        formula: row['formula'] == null
            ? null
            : ComputedFormula.fromJson(
                (jsonDecode(row['formula'] as String) as Map).cast<String, Object?>()),
        trackOnly: (row['track_only'] as int? ?? 0) == 1,
        sortOrder: row['sort_order'] as int? ?? 0,
        archived: (row['archived'] as int? ?? 0) == 1,
        createdAt: DateTime.parse(row['created_at'] as String),
      );
}
