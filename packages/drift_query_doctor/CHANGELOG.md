## 0.0.1

First release.

- `PlanAnalyzer`: turns `EXPLAIN QUERY PLAN` rows into full-scan, temp B-tree and automatic-index issues, with drift aliases mapped back to tables. sqlite's own tables are ignored.
- `QueryDoctor` interceptor and `withQueryDoctor()`: checks each distinct `SELECT`, `UPDATE` and `DELETE` once in debug builds and names the app's call site, also under `flutter_test`.
- `expectNoFullScans`: fails a test when queries in a block have issues.
- `QueryReportCollector`: records issues from every test isolate into one directory.
- `drift_query_doctor` command line:
  - `report`: merges a test run into Markdown or versioned JSON, with `--fail` as a CI gate and a `--baseline` of accepted issues.
  - `schema`: draws a `.sqlite` file without building the app.
  - `explain`: checks one statement against a `.sqlite` file.
- `SchemaMap` (Mermaid and JSON, with optional convention links) and `QueryDoctorReport` with firm and candidate index suggestions.
- Works with drift 2.34 and later and sqlite3 3.3 and later.
