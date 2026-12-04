import 'package:drift/drift.dart';

import 'plan_analyzer.dart';
import 'query_doctor.dart';

/// Thrown by [expectNoFullScans] when queries in its block have issues.
class QueryDoctorFailure implements Exception {
  /// A failure listing [reports].
  const QueryDoctorFailure(this.reports);

  /// The statements that had issues, with their plans.
  final List<QueryReport> reports;

  @override
  String toString() => [
    '${reports.length} quer${reports.length == 1 ? 'y has' : 'ies have'} '
        'plan issues:',
    for (final r in reports) '\n$r',
  ].join('\n');
}

/// Runs [action] and throws a [QueryDoctorFailure] if any query it sends to
/// [db] scans a table, sorts with a temp B-tree or needs an automatic index.
///
/// Uses drift's `runWithInterceptor`, so the database needs no setup:
///
/// ```dart
/// test('loads quick recipes with an index', () async {
///   await expectNoFullScans(db, () => db.quickRecipes().get());
/// });
/// ```
///
/// Plans depend on table statistics: an empty in-memory database may plan
/// differently from a device with real data. Pass small lookup tables in
/// [allowTables] and narrow [checks] to silence expected issues.
Future<T> expectNoFullScans<T>(
  DatabaseConnectionUser db,
  Future<T> Function() action, {
  Set<String> allowTables = const {},
  String? callSitePackage,
  Set<IssueKind> checks = const {
    IssueKind.fullScan,
    IssueKind.tempBTree,
    IssueKind.automaticIndex,
  },
}) async {
  final doctor = QueryDoctor(
    QueryDoctorOptions(
      checks: checks,
      allowTables: allowTables,
      callSitePackage: callSitePackage,
      onIssue: (_) {},
    ),
  );
  final result = await db.runWithInterceptor(action, interceptor: doctor);
  if (doctor.reports.isNotEmpty) throw QueryDoctorFailure(doctor.reports);
  return result;
}
