import '../local_db.dart';
import '../models/calorie_record.dart';

class CalorieDao {
  const CalorieDao();

  Future<int> insert(CalorieRecord record) async {
    final db = await LocalDb.instance.database;
    return db.insert('calorie_records', record.toMap());
  }

  Future<int> update(CalorieRecord record) async {
    final id = record.id;
    if (id == null) {
      throw ArgumentError('Cannot update a record without an id.');
    }
    final db = await LocalDb.instance.database;
    return db.update(
      'calorie_records',
      record.toMap(),
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<int> deleteById(int id) async {
    final db = await LocalDb.instance.database;
    return db.delete('calorie_records', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<CalorieRecord>> fetchForDay(DateTime day) async {
    final db = await LocalDb.instance.database;
    final range = _dayRange(day);
    final rows = await db.query(
      'calorie_records',
      where: 'record_time >= ? AND record_time < ?',
      whereArgs: [range.startMs, range.endMs],
      orderBy: 'record_time DESC, id DESC',
    );
    return rows.map(CalorieRecord.fromMap).toList();
  }

  Future<int> sumForDay(DateTime day) async {
    final db = await LocalDb.instance.database;
    final range = _dayRange(day);
    final result = await db.rawQuery(
      'SELECT SUM(kcal) as total FROM calorie_records WHERE record_time >= ? AND record_time < ?',
      [range.startMs, range.endMs],
    );
    final value = result.first['total'];
    if (value == null) {
      return 0;
    }
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    return 0;
  }

  _DayRange _dayRange(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    return _DayRange(
      startMs: start.millisecondsSinceEpoch,
      endMs: end.millisecondsSinceEpoch,
    );
  }
}

class _DayRange {
  const _DayRange({required this.startMs, required this.endMs});

  final int startMs;
  final int endMs;
}
