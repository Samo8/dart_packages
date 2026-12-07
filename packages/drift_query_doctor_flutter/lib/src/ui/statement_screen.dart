// material_ui replaces this from Flutter 3.47, but needs Dart 3.13; this
// package supports Flutter 3.35 and later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../inspector.dart';

/// One statement: its SQL, plan, call site, issues and suggested indexes.
class StatementScreen extends StatelessWidget {
  /// The detail of [sql] in [inspector].
  const StatementScreen({
    super.key,
    required this.inspector,
    required this.sql,
  });

  /// Where the statement is recorded.
  final QueryDoctorInspector inspector;

  /// The statement.
  final String sql;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Statement')),
    body: SelectableText(sql),
  );
}
