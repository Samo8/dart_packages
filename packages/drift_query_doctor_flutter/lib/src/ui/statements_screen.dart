// material_ui replaces this from Flutter 3.47, but needs Dart 3.13; this
// package supports Flutter 3.35 and later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../inspector.dart';

/// The inspector's home: statements as they run.
class StatementsScreen extends StatelessWidget {
  /// The home screen for [inspector].
  const StatementsScreen({super.key, required this.inspector});

  /// Whose statements to show.
  final QueryDoctorInspector inspector;

  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: AppBar(title: const Text('Query doctor')));
}
