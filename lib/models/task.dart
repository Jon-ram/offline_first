class Task {
  final String id;
  final String title;
  final bool isSynced;
  final DateTime updatedAt; // siempre UTC
  final bool isDeleted;

  const Task({
    required this.id,
    required this.title,
    required this.isSynced,
    required this.updatedAt,
    this.isDeleted = false,
  });

  Task copyWith({String? title, bool? isSynced, DateTime? updatedAt, bool? isDeleted}) => Task(
        id: id,
        title: title ?? this.title,
        isSynced: isSynced ?? this.isSynced,
        updatedAt: updatedAt ?? this.updatedAt,
        isDeleted: isDeleted ?? this.isDeleted,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'title': title,
        'is_synced': isSynced ? 1 : 0,
        'updated_at': updatedAt.toUtc().toIso8601String(),
        'is_deleted': isDeleted ? 1 : 0,
      };

  factory Task.fromMap(Map<String, Object?> m) => Task(
        id: m['id'] as String,
        title: m['title'] as String,
        isSynced: (m['is_synced'] as int) == 1,
        updatedAt: DateTime.parse(m['updated_at'] as String).toUtc(),
        isDeleted: (m['is_deleted'] as int) == 1,
      );
}
