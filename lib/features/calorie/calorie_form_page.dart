import 'package:flutter/material.dart';

import '../../data/models/calorie_record.dart';

class CalorieFormPage extends StatelessWidget {
  const CalorieFormPage({super.key, this.initialRecord});

  final CalorieRecord? initialRecord;

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: SafeArea(child: SizedBox.expand()));
  }
}
