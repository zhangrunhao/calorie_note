import 'package:flutter/material.dart';

import '../../data/dao/calorie_dao.dart';
import '../../data/models/calorie_record.dart';
import '../../shared/app_router.dart';
import '../../shared/date_time_utils.dart';

class CalorieFormPage extends StatefulWidget {
  const CalorieFormPage({super.key, this.initialRecord});

  final CalorieRecord? initialRecord;

  @override
  State<CalorieFormPage> createState() => _CalorieFormPageState();
}

class _CalorieFormPageState extends State<CalorieFormPage> {
  final CalorieDao _dao = const CalorieDao();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _kcalController = TextEditingController();

  DateTime _recordTime = DateTime.now();
  bool _saving = false;

  bool get _isEditing => widget.initialRecord != null;

  @override
  void initState() {
    super.initState();
    final record = widget.initialRecord;
    if (record == null) {
      return;
    }
    _nameController.text = record.name;
    _kcalController.text = record.kcal.toString();
    _recordTime = record.recordTime;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _kcalController.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1),
      initialDate: _recordTime,
    );
    if (date == null) {
      return;
    }
    if (!mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_recordTime),
    );
    if (time == null) {
      return;
    }
    if (!mounted) return;
    setState(() {
      _recordTime = DateTime(
        date.year,
        date.month,
        date.day,
        time.hour,
        time.minute,
      );
    });
  }

  Future<void> _save() async {
    if (_saving) {
      return;
    }
    final name = _nameController.text.trim();
    final kcalValue = int.tryParse(_kcalController.text.trim());
    if (name.isEmpty) {
      _showMessage('请输入名称');
      return;
    }
    if (kcalValue == null || kcalValue <= 0) {
      _showMessage('请输入正确的热量');
      return;
    }
    setState(() {
      _saving = true;
    });
    final now = DateTime.now();
    final initial = widget.initialRecord;
    final record = CalorieRecord(
      id: initial?.id,
      name: name,
      kcal: kcalValue,
      recordTime: _recordTime,
      createdAt: initial?.createdAt ?? now,
      updatedAt: now,
    );
    if (_isEditing) {
      await _dao.update(record);
    } else {
      await _dao.insert(record);
    }
    if (!mounted) return;
    AppRouter.pop(context, true);
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final title = _isEditing ? '修改记录' : '记录热量';
    final buttonLabel = _isEditing ? '保存修改' : '保存';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '名称',
                hintText: '例如：牛肉面',
              ),
              textInputAction: TextInputAction.next,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _kcalController,
              decoration: const InputDecoration(
                labelText: '热量(kcal)',
                hintText: '例如：560',
              ),
              keyboardType: TextInputType.number,
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('时间'),
              subtitle: Text(formatDateTime(_recordTime)),
              trailing: const Icon(Icons.edit_calendar),
              onTap: _pickDateTime,
            ),
            const SizedBox(height: 24),
            SizedBox(
              height: 48,
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(buttonLabel),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
