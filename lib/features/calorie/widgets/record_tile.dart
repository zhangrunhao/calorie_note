import 'package:flutter/material.dart';

import '../../../data/models/calorie_record.dart';
import '../../../shared/date_time_utils.dart';

class RecordTile extends StatelessWidget {
  const RecordTile({super.key, required this.record});

  final CalorieRecord record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(record.name, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  formatTime(record.recordTime),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
          Text(
            '${record.kcal} kcal',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
