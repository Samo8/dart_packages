## 0.2.0

Refined after a trial on a real Flutter app.

- Works with drift 2.34 and later and sqlite3 3.3 and later. `tool/check_downgrade.sh` and CI test at the lowest versions.
- Call sites name app code under `flutter_test`: `stack_trace`, `matcher` and test framework frames are skipped. New `callSitePackage` option prefers frames from the app's package.
- sqlite's own tables (`sqlite_*`, `pragma_*`) are ignored, and a doctor no longer reports another doctor's `EXPLAIN` and table lookup.
- Candidate index suggestions for full scans and sorts, read from the `WHERE` equality / `IN` columns and the `ORDER BY` columns. `QueryDoctorReport.suggestedIndexes` now returns `IndexSuggestion`s (breaking).
- `QueryReportCollector` (`package:drift_query_doctor/collector.dart`) writes reports from every test isolate into one directory, and `dart run drift_query_doctor:report <dir> [--out FILE]` merges them into Markdown or JSON. `QueryReport.fromJson` and `SchemaMap.fromJson` added.
- `SchemaMap.toMermaid(links: ...)` draws convention joins that have no foreign key, also as `QueryDoctorReport.links` and `--link`.
- README explains dev-dependency and app setups.

## 0.1.0

- `PlanAnalyzer`: turns `EXPLAIN QUERY PLAN` rows into full-scan, temp B-tree and automatic-index issues, with drift aliases mapped back to tables.
- `QueryDoctor` interceptor and `withQueryDoctor()`: checks each distinct `SELECT`, `UPDATE` and `DELETE` once in debug builds, with the app's call site.
- `expectNoFullScans`: fails a test when queries in a block have issues.
- `SchemaMap` (Mermaid and JSON) and `QueryDoctorReport` (Markdown and JSON) with suggested indexes.
