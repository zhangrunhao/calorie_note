import 'package:flutter/material.dart';

import 'features/calorie/home_page.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const CalorieNoteApp());
}

class CalorieNoteApp extends StatelessWidget {
  const CalorieNoteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Calorie Note',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
      ),
      home: const CalorieHomePage(),
    );
  }
}
