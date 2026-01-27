import 'package:flutter/material.dart';

import 'shared/app_router.dart';

void main() {
  // 确保flutter已准备好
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
      initialRoute: AppRouteNames.home,
      onGenerateRoute: AppRouter.onGenerateRoute,
    );
  }
}
