import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';

/// A fixed start time for seeded runs.
final t0 = DateTime.utc(2026, 1, 1, 12);

/// A call site in app code.
const appSite = 'RecipesDao.byTitle (package:cookbook/recipes_dao.dart 12:5)';

/// A call site in test code.
const testSite = 'main.<fn> (test/recipes_dao_test.dart 30:7)';

/// A report on [sql] reading [tables], with the given [issues].
QueryReport report(
  String sql, {
  List<QueryIssue> issues = const [],
  List<String> tables = const ['recipes'],
  List<PlanRow>? plan,
  String callSite = appSite,
}) => QueryReport(
  sql: sql,
  plan:
      plan ??
      [
        for (final t in tables)
          PlanRow(
            id: 2,
            parent: 0,
            detail: issues.isEmpty
                ? 'SEARCH $t USING INDEX ${t}_id (id=?)'
                : 'SCAN $t',
          ),
      ],
  issues: issues,
  tables: tables,
  callSite: callSite,
);

/// A full scan of [table].
QueryIssue scan(String table) =>
    QueryIssue(kind: IssueKind.fullScan, table: table, detail: 'SCAN $table');

/// A temp B-tree sort.
const sort = QueryIssue(
  kind: IssueKind.tempBTree,
  table: null,
  detail: 'USE TEMP B-TREE FOR ORDER BY',
);

/// Adds [n] runs of [sql] to [store], [ms] milliseconds each.
void runs(InspectorStore store, String sql, {int n = 1, int ms = 2}) {
  for (var i = 0; i < n; i++) {
    store.addRun(
      QueryRun(
        sql: sql,
        kind: RunKind.select,
        startedAt: t0.add(Duration(seconds: i)),
        duration: Duration(milliseconds: ms),
        rows: 3,
      ),
    );
  }
}
