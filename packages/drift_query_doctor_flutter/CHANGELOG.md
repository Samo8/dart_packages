## 0.0.1

First release.

- `withQueryDoctorInspector()`: attaches `drift_query_doctor` and times every run, feeding `QueryDoctorInspector.instance`. Does nothing in release and profile builds.
- `QueryDoctorInspector.builder` and `QueryDoctorOverlay`: a draggable button with an issue badge that opens the inspector on the app's own navigator. Left out of release builds.
- Screens: statements (issues first, filters by issue kind, table and app or test code, search), runs, tables, statement detail (SQL, plan tree, call site, issues, suggested indexes, timings) and table detail (columns, indexes, foreign keys, statements, suggestions).
- Export: Markdown, JSON and HTML reports, and one statement as Markdown, to the clipboard or to your own `onShare`.
- No plugin dependencies.
- `QueryDoctorInspector.show(context)` and `QueryDoctorScreen`: open the inspector from your own developer menu, without the floating button.
- Argument values are never stored. A failed run keeps only its error's type, sqlite result code and first message line, with quoted text replaced by `'…'`.
- `QueryDoctorInspector.enableOutsideDebug()`: opt in to the inspector in profile and release builds meant for developers. Off by default; builds that never call it leave the inspector out.
- Needs `drift_query_doctor` 0.0.2 or later (on pub.dev). Works from pub, git or a path without `dependency_overrides`.
