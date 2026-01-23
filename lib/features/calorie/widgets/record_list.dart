import 'package:flutter/material.dart';

import '../../../data/models/calorie_record.dart';
import 'empty_state.dart';
import 'record_tile.dart';

class RecordList extends StatelessWidget {
  const RecordList({super.key, required this.records});

  final List<CalorieRecord> records;

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) {
      return const EmptyState();
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: records.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final record = records[index];
        return RecordTile(record: record);
      },
    );
  }
}
