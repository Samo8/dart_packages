import 'package:drift_query_doctor/drift_query_doctor.dart';

void main() {
  // Plan of: SELECT * FROM "a" "t0" WHERE "t0"."name" = ? ORDER BY "t0"."name"
  const sql =
      'SELECT * FROM "a" "t0" WHERE "t0"."name" = ? '
      'ORDER BY "t0"."name"';
  const rows = [
    PlanRow(id: 2, parent: 0, detail: 'SCAN t0'),
    PlanRow(id: 10, parent: 0, detail: 'USE TEMP B-TREE FOR ORDER BY'),
  ];

  // Prints QueryIssue(fullScan, a, SCAN t0) and QueryIssue(tempBTree, ...).
  for (final issue in const PlanAnalyzer().analyze(rows, sql: sql)) {
    print(issue);
  }
}
