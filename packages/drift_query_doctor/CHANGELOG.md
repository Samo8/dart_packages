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
- HTML diagram: `schema -f html`, `report -f html` (or `--out *.html`), `SchemaMap.toHtml()` and `QueryDoctorReport.toHtml()` write one self-contained page that opens from `file://` with no network.
  - The layout is computed the same way every time: the most-joined table in the middle, tables without joins packed next to the main group, and the initial view fit to the screen.
  - Orthogonal edges run from column to column around the cards, with a hover label. Self-joins are drawn as loops.
  - Zoom, pan, drag tables, search, save as SVG, and light or dark.
  - Report overlay: tables and columns coloured by issue, a side panel per table with statements, plans, call sites and suggested indexes, and a toggle to hide `test/` call sites.
  - A "Code → tables" view.
- `QueryDoctorOptions.onQuery` and `QueryReportCollector(recordAll: true)` record clean statements too, with the tables each statement reads (`QueryReport.tables`). The report lists them as `cleanStatements`.
- The Mermaid output leaves index names out of attribute rows, so GitHub draws narrower boxes.
- Works with drift 2.34 and later and sqlite3 3.3 and later.
