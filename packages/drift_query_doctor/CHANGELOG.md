## 0.1.0

- `PlanAnalyzer`: turns `EXPLAIN QUERY PLAN` rows into full-scan, temp B-tree and automatic-index issues, with drift aliases mapped back to tables.
- `QueryDoctor` interceptor and `withQueryDoctor()`: checks each distinct `SELECT`, `UPDATE` and `DELETE` once in debug builds, with the app's call site.
- `expectNoFullScans`: fails a test when queries in a block have issues.
- `SchemaMap` (Mermaid and JSON) and `QueryDoctorReport` (Markdown and JSON) with suggested indexes.
