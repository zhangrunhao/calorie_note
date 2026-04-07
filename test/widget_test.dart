import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:calorie_note/main.dart';

void main() {
  testWidgets('app boots with an empty page shell', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const CalorieNoteApp());

    expect(find.byType(Scaffold), findsOneWidget);
    expect(find.byType(SafeArea), findsOneWidget);
  });
}
