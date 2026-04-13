import 'package:flutter/material.dart';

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
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.teal),
      home: const Scaffold(
        body: SafeArea(
          child: Center(
            child: Text('Database layer only'),
          ),
        ),
      ),
    );
  }
}
