class Category {
  const Category({
    required this.id,
    required this.name,
    required this.color,
    this.sortOrder = 0,
  });

  final String id;
  final String name;

  /// ARGB color value.
  final int color;
  final int sortOrder;

  Category copyWith({String? name, int? color, int? sortOrder}) => Category(
        id: id,
        name: name ?? this.name,
        color: color ?? this.color,
        sortOrder: sortOrder ?? this.sortOrder,
      );

  Map<String, Object?> toJson() =>
      {'id': id, 'name': name, 'color': color, 'sortOrder': sortOrder};

  factory Category.fromJson(Map<String, Object?> json) => Category(
        id: json['id'] as String,
        name: json['name'] as String,
        color: (json['color'] as num).toInt(),
        sortOrder: (json['sortOrder'] as num?)?.toInt() ?? 0,
      );

  Map<String, Object?> toRow() =>
      {'id': id, 'name': name, 'color': color, 'sort_order': sortOrder};

  factory Category.fromRow(Map<String, Object?> row) => Category(
        id: row['id'] as String,
        name: row['name'] as String,
        color: row['color'] as int,
        sortOrder: row['sort_order'] as int? ?? 0,
      );
}

/// Mood and free-text note for a whole day.
class DayNote {
  const DayNote({required this.date, this.mood, this.note});

  final String date;

  /// 1 (bad) … 5 (great).
  final int? mood;
  final String? note;

  bool get isEmpty => mood == null && (note == null || note!.trim().isEmpty);

  Map<String, Object?> toJson() => {'date': date, 'mood': mood, 'note': note};

  factory DayNote.fromJson(Map<String, Object?> json) => DayNote(
        date: json['date'] as String,
        mood: (json['mood'] as num?)?.toInt(),
        note: json['note'] as String?,
      );

  Map<String, Object?> toRow() => toJson();

  factory DayNote.fromRow(Map<String, Object?> row) => DayNote.fromJson(row);
}
