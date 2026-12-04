## 0.0.1

First release.

- `PlanAnalyzer`: turns `EXPLAIN QUERY PLAN` rows into full-scan, temp B-tree and automatic-index issues, with drift aliases mapped back to tables. sqlite's own tables are ignored.
- `QueryDoctor` interceptor and `withQueryDoctor()`: checks each distinct `SELECT`, `UPDATE` and `DELETE` once in debug builds and names the app's call site, also under `flutter_test`.
- `expectNoFullScans`: fails a test when queries in a block have issues.
- `QueryReportCollector` and `dart run drift_query_doctor:report`: collect issues from every test isolate and merge them into Markdown or JSON.
- `SchemaMap` (Mermaid and JSON, with optional convention links) and `QueryDoctorReport` with firm and candidate index suggestions.
- Works with drift 2.34 and later and sqlite3 3.3 and later.
