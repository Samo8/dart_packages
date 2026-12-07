## 0.0.1

First release.

- `withQueryDoctorInspector()`: attaches `drift_query_doctor` and times every run, feeding `QueryDoctorInspector.instance`. Does nothing in release and profile builds.
- `QueryDoctorInspector.builder` and `QueryDoctorOverlay`: a draggable button with an issue badge that opens the inspector on the app's own navigator. Left out of release builds.
- Screens: statements (issues first, filters by issue kind, table and app or test code, search), runs, tables, statement detail (SQL, plan tree, call site, issues, suggested indexes, timings) and table detail (columns, indexes, foreign keys, statements, suggestions).
- Export: Markdown, JSON and HTML reports, and one statement as Markdown, to the clipboard or to your own `onShare`.
- No plugin dependencies.
