import 'package:calorie_note/data/models/calorie_record.dart';
import 'package:flutter/material.dart';

import '../../data/dao/calorie_dao.dart';
import '../../shared/date_time_utils.dart';
import '../../shared/app_router.dart';
import 'widgets/record_button.dart';
import 'widgets/record_list.dart';
import 'widgets/summary_card.dart';

class CalorieHomePage extends StatefulWidget {
  const CalorieHomePage({super.key});

  @override
  State<CalorieHomePage> createState() => _CalorieHomePageState();
}

class _CalorieHomePageState extends State<CalorieHomePage> {
  final CalorieDao _dao = const CalorieDao();

  DateTime _selectedDate = DateTime.now();
  List<CalorieRecord> _records = const [];
  int _totalKcal = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadForDate(_selectedDate);
  }

  // 加载某一天的数据
  Future<void> _loadForDate(DateTime date) async {
    setState(() => _loading = true);
    final records = await _dao.fetchForDay(date);
    final total = await _dao.sumForDay(date);
    setState(() {
      _selectedDate = date;
      _records = records;
      _totalKcal = total;
      _loading = false;
    });
  }

  // 添加数据
  Future<void> _openForm([CalorieRecord? record]) async {
    final created = await AppRouter.pushCalorieForm(context, record: record);
    if (created == true) {
      await _loadForDate(_selectedDate);
    }
  }

  Future<void> _confirmDelete(CalorieRecord record) async {
    final id = record.id;
    if (id == null) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('删除记录'),
          content: Text('确定删除「${record.name}」这条记录吗？'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) {
      return;
    }
    await _dao.deleteById(id);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('已删除')));
    await _loadForDate(_selectedDate);
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isToday =
        _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
    final title = isToday ? '今日热量' : '热量记录';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  SummaryCard(
                    totalKcal: _totalKcal,
                    dateLabel: isToday ? '今天' : formatDateTime(_selectedDate),
                  ),
                  RecordButton(onPressed: _openForm),
                  Expanded(
                    child: RecordList(
                      records: _records,
                      onEdit: _openForm,
                      onDelete: _confirmDelete,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
