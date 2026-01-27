import 'package:flutter/material.dart';

import '../data/models/calorie_record.dart';
import '../features/calorie/calorie_form_page.dart';
import '../features/calorie/home_page.dart';

/// Central place for route names and navigation helpers.
class AppRouteNames {
  static const String home = '/';
  static const String calorieForm = '/calorie-form';
}

class AppRouter {
  const AppRouter._();

  /// Use this in MaterialApp.onGenerateRoute so all routes are defined here.
  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case AppRouteNames.home:
        return MaterialPageRoute(
          builder: (_) => const CalorieHomePage(),
          settings: settings,
        );
      case AppRouteNames.calorieForm:
        final record = settings.arguments;
        return MaterialPageRoute(
          builder: (_) => CalorieFormPage(
            initialRecord: record is CalorieRecord ? record : null,
          ),
          settings: settings,
        );
      default:
        return MaterialPageRoute(
          builder: (_) => const CalorieHomePage(),
          settings: settings,
        );
    }
  }

  /// Unified push method for named routes.
  static Future<T?> push<T extends Object?>(
    BuildContext context,
    String routeName, {
    Object? arguments,
  }) {
    // Do not pass the generic type to pushNamed here. With named routes,
    // Flutter will cast the returned Route<dynamic> to Route<T>, which can
    // fail at runtime (e.g., MaterialPageRoute<dynamic> -> Route<bool?>).
    return Navigator.of(context)
        .pushNamed(routeName, arguments: arguments)
        .then<T?>((value) => value as T?);
  }

  /// Unified pop method with an optional result.
  static void pop<T extends Object?>(BuildContext context, [T? result]) {
    Navigator.of(context).pop<T>(result);
  }

  /// Typed helper: open the calorie form page.
  static Future<bool?> pushCalorieForm(
    BuildContext context, {
    CalorieRecord? record,
  }) {
    return push<bool>(
      context,
      AppRouteNames.calorieForm,
      arguments: record,
    );
  }
}
