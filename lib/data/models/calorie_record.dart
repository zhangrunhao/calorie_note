class CalorieRecord {
  const CalorieRecord({
    this.id,
    required this.name,
    required this.kcal,
    required this.recordTime,
    required this.createdAt,
    required this.updatedAt,
  });

  final int? id;
  final String name;
  final int kcal;
  final DateTime recordTime;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, Object?> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'kcal': kcal,
      'record_time': recordTime.millisecondsSinceEpoch,
      'created_at': createdAt.millisecondsSinceEpoch,
      'updated_at': updatedAt.millisecondsSinceEpoch,
    };
  }

  factory CalorieRecord.fromMap(Map<String, Object?> map) {
    return CalorieRecord(
      id: map['id'] as int?,
      name: map['name'] as String,
      kcal: map['kcal'] as int,
      recordTime: DateTime.fromMillisecondsSinceEpoch(
        map['record_time'] as int,
      ),
      createdAt: DateTime.fromMillisecondsSinceEpoch(map['created_at'] as int),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(map['updated_at'] as int),
    );
  }
}
