import 'package:flutter/material.dart';

/// Read the exact loaded Branch Management typography, including its font family.
abstract final class AdminPageHeadingStyle {
  static TextStyle? title(BuildContext context) => Theme.of(context).textTheme.headlineMedium;
  static TextStyle? subtitle(BuildContext context) => Theme.of(context).textTheme.bodyMedium;
}
