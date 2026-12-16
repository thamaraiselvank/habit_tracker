/// One habit's value on one logical day.
///
/// [value] is a `bool` for boolean habits, a `double` for number / duration /
/// time habits (duration and time in minutes) and a `String` for text habits.
class Entry {
  const Entry({
    required this.habitId,
    required this.date,
    this.value,
    this.skipped = false,
    this.note,
    required this.updatedAt,
  });

  final String habitId;

  /// Logical day as `YYYY-MM-DD`.
  final String date;
  final Object? value;

  /// Deliberately skipped (sick day, travel…): neither success nor failure.
  final bool skipped;
  final String? note;
  final DateTime updatedAt;

  bool get hasValue => value != null && !(value is String && (value as String).trim().isEmpty);

  Entry copyWith({Object? value, bool clearValue = false, bool? skipped, String? note}) => Entry(
        habitId: habitId,
        date: date,
        value: clearValue ? null : (value ?? this.value),
        skipped: skipped ?? this.skipped,
        note: note ?? this.note,
        updatedAt: DateTime.now(),
      );

  Map<String, Object?> toJson() => {
        'habitId': habitId,
        'date': date,
        'value': value,
        'skipped': skipped,
        'note': note,
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory Entry.fromJson(Map<String, Object?> json) {
    var value = json['value'];
    if (value is int) value = value.toDouble();
    return Entry(
      habitId: json['habitId'] as String,
      date: json['date'] as String,
      value: value,
      skipped: json['skipped'] as bool? ?? false,
      note: json['note'] as String?,
      updatedAt: DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
    );
  }

  Map<String, Object?> toRow() => {
        'habit_id': habitId,
        'date': date,
        'bool_value': value is bool ? ((value as bool) ? 1 : 0) : null,
        'num_value': value is num ? (value as num).toDouble() : null,
        'text_value': value is String ? value : null,
        'skipped': skipped ? 1 : 0,
        'note': note,
        'updated_at': updatedAt.toIso8601String(),
      };

  factory Entry.fromRow(Map<String, Object?> row) {
    Object? value;
    if (row['bool_value'] != null) {
      value = row['bool_value'] == 1;
    } else if (row['num_value'] != null) {
      value = (row['num_value'] as num).toDouble();
    } else if (row['text_value'] != null) {
      value = row['text_value'] as String;
    }
    return Entry(
      habitId: row['habit_id'] as String,
      date: row['date'] as String,
      value: value,
      skipped: (row['skipped'] as int? ?? 0) == 1,
      note: row['note'] as String?,
      updatedAt: DateTime.tryParse(row['updated_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}
