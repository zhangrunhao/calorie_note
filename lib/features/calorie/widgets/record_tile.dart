import 'package:flutter/material.dart';

import '../../../data/models/calorie_record.dart';
import '../../../shared/date_time_utils.dart';

enum _RecordAction { edit, delete }

class RecordTile extends StatelessWidget {
  const RecordTile({
    super.key,
    required this.record,
    this.onEdit,
    this.onDelete,
  });

  final CalorieRecord record;
  final ValueChanged<CalorieRecord>? onEdit;
  final ValueChanged<CalorieRecord>? onDelete;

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
          const SizedBox(width: 4),
          PopupMenuButton<_RecordAction>(
            tooltip: '更多操作',
            onSelected: (action) {
              switch (action) {
                case _RecordAction.edit:
                  onEdit?.call(record);
                  break;
                case _RecordAction.delete:
                  onDelete?.call(record);
                  break;
              }
            },
            itemBuilder: (context) => const [
              PopupMenuItem(
                value: _RecordAction.edit,
                child: ListTile(
                  leading: Icon(Icons.edit),
                  title: Text('修改'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: _RecordAction.delete,
                child: ListTile(
                  leading: Icon(Icons.delete),
                  title: Text('删除'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
