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
- Statement rows lead with the call site's member and file, then the SQL, and show the typical time: the median of runs after the first, which also pays for the plan check. The detail shows typical, first-run and max times, with the first run labelled "includes plan check".
- Sort by impact (the default: open issues first, then runs × typical time), newest or most runs.
- The source filter defaults to app code, like the CLI's app-first counting.
- Accept a statement's issues: hidden from "Issues only" and the badge, and known in reports. Export them as a baseline file that the CLI's `--baseline` reads, and load one with `loadBaseline` or `baseline =`.
- `onShare` may take `{Rect? origin}`, the share button's rectangle, for `sharePositionOrigin` on iPad. Two-argument functions still work.
- `watch()` queries: a "stream" chip, re-runs after table changes counted apart from the first fetch, and "Stream query (drift re-runs it after table changes)" instead of an empty call site, in the list, the detail and Markdown. Add `.traced()` to see the line that created the stream.
- Needs `drift_query_doctor` 0.0.3 or later (on pub.dev). Works from pub, git or a path without `dependency_overrides`.
