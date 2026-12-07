# drift_query_doctor_flutter: plan

## Context
`drift_query_doctor` (pure Dart, 0.0.1) prints issues to the console or writes reports in tests and CI. Developers want to see the same data inside a running debug app, the way Alice shows HTTP calls. This adds a separate, optional Flutter package. The core stays pure Dart.

## Decisions (one each)
- **Setup:** two touch points.
  1. `NativeDatabase(file).withQueryDoctorInspector()` instead of `withQueryDoctor()`, with the same optional `QueryDoctorOptions`.
  2. `MaterialApp(builder: QueryDoctorInspector.builder)` (or wrap `child` by hand when `builder` is already used).
  A default `QueryDoctorInspector.instance` connects the two, so nothing has to be passed between them.
- **Opening:** a small draggable floating button with an issue-count badge, added by `builder`. It pushes the inspector's screens on the app's root navigator, found below the overlay, so Android's back button and the app's theme work as usual, and no `navigatorKey` is needed. A long press hides the button until the next restart. No shake (needs `sensors_plus`) and no notification (needs a plugin).
- **Diagram:** native Flutter screens for lists, details and tables. The existing HTML diagram is exported (copied), not shown in a WebView. `webview_flutter` is a plugin, does not run on Windows, Linux or web, and the page is built for a desktop browser.
- **Sharing:** no plugins (Alice ships `share_plus`, `path_provider`, `open_file` and `permission_handler` in its core; this package ships none). Copy SQL, Markdown, JSON or HTML to the clipboard, plus an optional `onShare(String fileName, String text)` that the app can connect to `share_plus`. The README shows the 3-line snippet.
- **Counts and timings:** recorded in the Flutter package by its own interceptor, wrapped outside the doctor, so it never sees the doctor's own `EXPLAIN` statements. The core does not change for this.

## Data flow
```
executor
  .interceptWith(QueryDoctor(options + store callbacks))   // core: explain once per SQL
  .interceptWith(_RunRecorder(store))                      // flutter pkg: every run, Stopwatch, row count
```
- `InspectorStore` (pure Dart, no Flutter imports, so it is testable with `dart test`-style unit tests):
  - `statements`: a `Map<sql, StatementEntry>` with the `QueryReport` (it arrives after `EXPLAIN`, through `onQuery`), the run count, total and max duration, the last run time, and app or test.
  - `runs`: a ring buffer of the last N runs (default 500, set with `maxRuns`). Distinct statements are capped at 1000 (`maxStatements`): the oldest clean ones go first.
  - `Stream<void> changes`, throttled to one event per frame (about 16 ms), and `snapshot()` for the UI.
  - `clear()` also calls `QueryDoctor.reset()`, so statements are explained again.
- Callbacks: `onQuery` → store (`recordAll` behaviour), `onIssue` → store, then the user's own `onIssue`/`onQuery` (or `print` by default, as today).
- Schema: read on demand with `SchemaMap.readWith((sql, args) => executor.runSelect(...))` on the captured inner executor, inside `QueryDoctor.unchecked`. No `db` handle is needed.
- Per-table data, issues and suggestions reuse `QueryDoctorReport(schema:, reports:, includeTests:)`: `byTable`, `suggestionsFor`, `suggestedIndexes`, `tablesNotChecked`, `toMarkdown`, `toJson`, `toHtml`.

## Small additions to the core (separate, minimal steps, released as 0.0.2)
1. `QueryDoctorOptions.copyWith(...)`, so the inspector can add its callbacks to the user's options. Test: copy keeps every field and overrides only the ones passed.
2. Make the `assertsEnabled` check public (or export a `queryDoctorEnabled` getter), so both packages share one rule. Test: true under `dart test`.
3. Nothing else: the HTML is already public (`QueryDoctorReport.toHtml`, `SchemaMap.toHtml`), and counts and timings stay in the Flutter package.

Until 0.0.2 is published, the Flutter package resolves the core through the workspace. Publish the core first, then the Flutter package with `drift_query_doctor: ^0.0.2`.

## Screens
1. **Statements** (home):
   - Statements with issues first, then by last run.
   - Each row shows issue-kind chips, the first line of SQL, tables, run count, max time and an app/test badge.
   - Filters: issue kind, table, app/test/all, and "issues only" (on by default). A search box matches SQL, tables and call site.
   - Tabs: *Statements* (distinct), *Runs* (live log of the ring buffer, newest first), *Tables*.
2. **Statement detail:**
   - SQL formatted and selectable, with a copy button.
   - Plan tree from `planText`, with offending rows highlighted.
   - Call site, with a copy button.
   - Issues with a one-line explanation of each kind.
   - Suggested `CREATE INDEX` from `suggestionsFor`, each with a copy button, low-value ones marked.
   - Counts and timings.
3. **Tables:** a list from `SchemaMap`, with an issue count per table and "not checked" or "only written" marks.
   - Table detail: columns (PK, boolean, FK), indexes, foreign keys in and out, the statements that read or write it, and its suggestions.
4. **Export** (app-bar menu): copy Markdown, JSON or HTML report, or a single statement as Markdown. `onShare` is used when set.

## Flutter versions
`package:flutter/material.dart` is deprecated from Flutter 3.47 in favour of `material_ui`, which needs Dart 3.13. The package keeps Flutter 3.35+ and imports `material.dart` with a line-level `ignore: deprecated_member_use`. Move to `material_ui` when the floor is raised.

## Release safety
- `withQueryDoctorInspector()` returns `this` unless `kDebugMode` (a constant, so the store, recorder and doctor are left out of release builds) and asserts are on.
- `QueryDoctorInspector.builder` returns `child` unchanged when `!kDebugMode`. `kDebugMode` is a `const`, so the UI is tree-shaken from release and profile builds.
- No plugin dependencies, so no native code ships.
- Test: a unit test passes `enabled: false` to `attachInspector` and `QueryDoctorOverlay` and gets the same executor and child back. `tool/check_release.sh` builds the example as a release APK in CI and fails if `InspectorStore`, `RunRecorder`, `QueryDoctorOverlay` or any screen is in the snapshot. Checked locally on an iOS release build: only the name of the `QueryDoctorInspector.builder` passthrough remains.

## Package setup
- `packages/drift_query_doctor_flutter/`: `pubspec.yaml` (`resolution: workspace`, `version: 0.0.1`, `flutter: sdk`, `drift`, `drift_query_doctor`), `lib/drift_query_doctor_flutter.dart`, `lib/src/{store,recorder,inspector,widgets/…}`, `example/` (a Flutter app using the recipe schema: `recipes`, `steps`, `reviews`, `photos`, with one indexed and one unindexed query, on `NativeDatabase.memory()`), `test/`, `README.md`, `CHANGELOG.md`, `LICENSE`, `analysis_options.yaml`, `doc/PLAN.md`.
- Root `pubspec.yaml`: add the package to `workspace:`. The root now needs `flutter pub get`. Update the root `CLAUDE.md` line about it.
- CI:
  - New `.github/workflows/drift_query_doctor_flutter.yaml` with `subosito/flutter-action`: `flutter pub get`, `flutter analyze --fatal-infos`, `flutter test`, and the release-build check, triggered on its own paths.
  - **The existing core workflow breaks:** `dart pub get` at a root with a Flutter member fails. Switch it to `flutter-action` plus `flutter pub get` / `flutter pub downgrade`, and keep `dart test` in the core.

## Ordered work list (each with its test)
1. ~~Core `copyWith` + public enabled flag → core unit tests. CHANGELOG 0.0.2.~~ Done, published as 0.0.2.
2. ~~Scaffold the package, add it to the workspace, fix the core CI → `flutter pub get` at the root, then the core `dart test` and an empty `flutter test` pass.~~ Done; `publish_to: none` until step 11.
3. ~~`InspectorStore` (caps, ordering, merge of the report into its entry, app/test re-report, `clear`) → unit tests.~~ Done in `lib/src/store.dart`.
4. ~~`_RunRecorder` + `withQueryDoctorInspector()` → integration test on `NativeDatabase.memory()`: counts and timings recorded, `EXPLAIN` not counted, report attached, user callbacks still called, release path returns `this`.~~ Done: `RunRecorder` in `lib/src/recorder.dart`, `QueryDoctorInspector.attach` in `lib/src/inspector.dart`. The recorder's frames are skipped, so call sites stay on app code.
5. ~~Schema read through the executor → test: tables, indexes and FKs match `SchemaMap.read(db)`, and no extra statements are recorded.~~ Done: `QueryDoctorInspector.readSchema`.
6. ~~Floating button + panel (`builder`) → widget tests: the badge count updates, tapping opens the panel, back closes it, the release path returns `child`.~~ Done: `QueryDoctorOverlay` in `lib/src/ui/overlay.dart`.
7. ~~Statements screen (sort, filters, search, Runs tab) → widget tests with a seeded store.~~ Done: `lib/src/ui/statements_screen.dart`, filters in `lib/src/ui/filter.dart`.
8. ~~Statement detail (plan tree, suggestions, copy) → widget tests, with a mocked `Clipboard` channel.~~ Done: `lib/src/ui/statement_screen.dart`.
9. ~~Tables screens → widget tests.~~ Done: `lib/src/ui/tables_screen.dart`.
10. ~~Export menu + `onShare` → widget tests: the clipboard holds output equal to `toMarkdown()`, `toJson()` or `toHtml()`, and `onShare` gets the file name and text.~~ Done: `lib/src/export.dart`.
11. ~~Example app, README (setup, screenshots, the `share_plus` snippet, release notes), CHANGELOG 0.0.1, CI workflow incl. the release-build check → CI green, `flutter pub publish --dry-run` passes.~~ Done. The release check builds an Android APK (`tool/check_release.sh`): Flutter web cannot compile `NativeDatabase`.

## Verification
- `flutter pub get` at the root, then `dart test` in `packages/drift_query_doctor` and `flutter test` in `packages/drift_query_doctor_flutter`.
- Run the example on a simulator: trigger the unindexed query, see the badge, open the detail, copy the `CREATE INDEX`, and copy the Markdown report.
- `tool/check_release.sh`: no inspector code in a release build of the example.

## After a first trial in an app

1. ~~`QueryDoctorInspector.show(context, {rootNavigator})` and an exported `QueryDoctorScreen`, to open it from a developer menu.~~ Done.
2. ~~Installing from git or a path: documented. `drift_query_doctor` 0.0.2 is on pub.dev, so no override is needed; an app's own `drift_query_doctor: ^0.0.1` conflicts and must become `^0.0.2`.~~ Done.
3. ~~Argument values are never stored; failed runs keep the error's type, code and first line with quoted text replaced (`lib/src/errors.dart`).~~ Done.
4. ~~`QueryDoctorInspector.enableOutsideDebug()`, off by default. Only that method creates the object that attaches outside debug, so builds that never call it still leave the inspector out (checked on iOS release builds both ways).~~ Done.

## After a second trial

1. ~~Typical time (median after the first run) in the list; first run labelled "includes plan check" in the detail.~~ Done.
2. ~~Rows lead with the call site's member and file, then the SQL.~~ Done.
3. ~~Accept issues for the session; export and load a baseline the CLI reads.~~ Done. Flutter's `Baseline` widget clashes with the core's, so `loadBaseline(String)` avoids naming the type.
4. ~~Sort: impact (default), newest, most runs.~~ Done.
5. ~~Source filter defaults to app code.~~ Done.
6. ~~`onShare` may take `{Rect? origin}`; two-argument functions still work, since a function with an extra optional named parameter is a subtype.~~ Done.

## After a third trial

1. ~~Stream queries: the doctor marks a statement as a stream when drift's stream store frame comes before any app frame (async stack chains add app frames after it, which point at whatever changed the table). `stream.traced()` keeps the creating stack in a zone value, so later runs get that call site; it is a no-op when no doctor exists.~~ Done.
2. ~~Without `traced()`, rows read "Stream query (drift re-runs it after table changes)" in the list, detail, Markdown, JSON (`callSiteKind: "stream"`) and HTML.~~ Done.
3. ~~List: a stream chip and re-runs counted apart from first runs; the Runs tab marks stream runs.~~ Done.
