import 'package:uuid/uuid.dart';

import '../models/category.dart';
import '../models/habit.dart';

class HabitTemplate {
  const HabitTemplate(this.categories, this.habits);

  final List<Category> categories;
  final List<Habit> habits;
}

/// Builds the starter set of habits based on the original Excel sheet.
/// Every habit and goal can be edited afterwards.
HabitTemplate buildDefaultTemplate({DateTime? now, int startSortOrder = 0}) {
  const uuid = Uuid();
  final created = now ?? DateTime.now();

  Category cat(String name, int color, int order) =>
      Category(id: uuid.v4(), name: name, color: color, sortOrder: order);

  final sleep = cat('Sleep', 0xFF5C6BC0, 0);
  final morning = cat('Morning', 0xFFFFA726, 1);
  final health = cat('Health & Fitness', 0xFF66BB6A, 2);
  final mind = cat('Mind', 0xFF26A69A, 3);
  final digital = cat('Digital', 0xFFEF5350, 4);
  final night = cat('Night', 0xFF7E57C2, 5);
  final work = cat('Work', 0xFF42A5F5, 6);
  final leisure = cat('Leisure', 0xFFEC407A, 7);

  var order = startSortOrder;
  Habit h(
    String name,
    HabitType type,
    Category c,
    String icon, {
    String? unit,
    Goal? goal,
    Schedule schedule = const Schedule.daily(),
    bool trackOnly = false,
    ComputedFormula? formula,
    String? id,
  }) => Habit(
    id: id ?? uuid.v4(),
    name: name,
    type: type,
    unit: unit,
    icon: icon,
    color: c.color,
    categoryId: c.id,
    goal: goal,
    schedule: schedule,
    trackOnly: trackOnly,
    formula: formula,
    sortOrder: order++,
    createdAt: created,
  );

  const weekdays = Schedule.weekdays([1, 2, 3, 4, 5]);
  final sleepTimeId = uuid.v4();
  final wakeTimeId = uuid.v4();
  final loginId = uuid.v4();
  final logoutId = uuid.v4();

  final habits = <Habit>[
    h(
      'Sleep Time',
      HabitType.time,
      sleep,
      '🛏️',
      id: sleepTimeId,
      goal: const Goal(operator: GoalOperator.atMost, target: 23 * 60 + 30),
    ),
    h(
      'Get up Time',
      HabitType.time,
      sleep,
      '⏰',
      id: wakeTimeId,
      goal: const Goal(operator: GoalOperator.atMost, target: 7 * 60 + 30),
    ),
    h(
      'Sleep Hours',
      HabitType.computed,
      sleep,
      '😴',
      goal: const Goal(operator: GoalOperator.atLeast, target: 7 * 60),
      formula: ComputedFormula(fromHabitId: sleepTimeId, toHabitId: wakeTimeId),
    ),
    h('No Phone Before 9AM', HabitType.boolean, morning, '📵'),
    h('Skin Care (M)', HabitType.boolean, morning, '🧴'),
    h('Exercise', HabitType.boolean, health, '🏋️'),
    h('Breathing Exercise', HabitType.boolean, health, '🌬️'),
    h(
      'Exercise Timing',
      HabitType.duration,
      health,
      '⏱️',
      unit: 'min',
      goal: const Goal(operator: GoalOperator.atLeast, target: 20),
    ),
    h(
      'Walking',
      HabitType.number,
      health,
      '🚶',
      unit: 'km',
      goal: const Goal(operator: GoalOperator.atLeast, target: 3),
    ),
    h(
      'Meditation',
      HabitType.duration,
      mind,
      '🧘',
      unit: 'min',
      goal: const Goal(operator: GoalOperator.atLeast, target: 5),
    ),
    h(
      'Reading Book',
      HabitType.number,
      mind,
      '📖',
      unit: 'pages',
      goal: const Goal(operator: GoalOperator.atLeast, target: 10),
    ),
    h(
      'Phone Usage',
      HabitType.duration,
      digital,
      '📱',
      unit: 'h',
      goal: const Goal(operator: GoalOperator.atMost, target: 3 * 60),
    ),
    h(
      'Tea',
      HabitType.number,
      digital,
      '🍵',
      unit: 'cups',
      goal: const Goal(operator: GoalOperator.atMost, target: 2),
    ),
    h('No Phone After 10PM', HabitType.boolean, night, '🌙'),
    h('Skin Care (N)', HabitType.boolean, night, '✨'),
    h('Brushing Night', HabitType.boolean, night, '🪥'),
    h('Login (Work)', HabitType.time, work, '💼', id: loginId, schedule: weekdays, trackOnly: true),
    h('Logout (Work)', HabitType.time, work, '🏠', id: logoutId, schedule: weekdays, trackOnly: true),
    h(
      'Working Hours',
      HabitType.computed,
      work,
      '🕘',
      schedule: weekdays,
      trackOnly: true,
      formula: ComputedFormula(fromHabitId: loginId, toHabitId: logoutId),
    ),
    h('Actual Working Hours', HabitType.duration, work, '✅', unit: 'h', schedule: weekdays, trackOnly: true),
    h('With Friends', HabitType.duration, leisure, '🧑‍🤝‍🧑', unit: 'h', trackOnly: true),
    h('Movies count', HabitType.number, leisure, '🎬', unit: 'movies', trackOnly: true),
    h('Movies Name', HabitType.text, leisure, '🎞️', trackOnly: true),
  ];

  return HabitTemplate([sleep, morning, health, mind, digital, night, work, leisure], habits);
}
