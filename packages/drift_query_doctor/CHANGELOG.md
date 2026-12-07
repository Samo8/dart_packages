## 0.0.3

- Stream queries: statements drift runs for a `watch()` stream, when it is listened to and again after table changes, are marked `QueryReport.isStream`. They have no app frame on the stack, so instead of an empty call site, reports, Markdown, the HTML page and `toString` say "Stream query (drift re-runs it after table changes)". JSON has `callSiteKind`: `app`, `test`, `stream` or null.
- `stream.traced()` (`TracedStream`): remembers the line that created a stream, e.g. `select(recipes).watch().traced()`, so its statement gets that call site, also on later runs. Does nothing until a `QueryDoctor` exists, as in release builds.

## 0.0.2

- `QueryDoctorOptions.copyWith`, so a package or app can add its own callbacks to existing options.
- `queryDoctorEnabled`: whether the doctor runs (asserts on). `withQueryDoctor()` uses it, and packages built on the doctor can follow the same rule.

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
- App first: statements run from test code (`test/`, `integration_test/`, `*_test.dart`) are listed apart and don't flag tables, add suggestions or fail `--fail`. `report --include-tests` and `QueryDoctorReport(includeTests: true)` count them. The summary has `testStatements`.
- Writes: with `onQuery`, `INSERT` statements are recorded too, with their table. The summary and Markdown list `tablesNotChecked` and `tablesOnlyWritten`.
- Index suggestions: none for `--allow-tables` tables or test-only issues, and one per statement. A shorter suggestion is merged into a longer one it starts. Low-value candidates (boolean columns, the only column of a tiny table) are marked and ranked last.
- Call sites: `QueryDoctorOptions.skipFrames` skips helper frames. The collector's own schema lookups are never recorded; `QueryDoctor.unchecked` does the same for any block.
- `explain --with-index "CREATE INDEX …"` (repeatable) applies indexes to an in-memory copy and shows the plan before and after, side by side or as JSON. `--fail` checks the after plan.
- HTML page: an expandable key that explains every mark. Tables only written to are dashed, unchecked ones grey. Tooltips stay inside the window and list index names one per line.
- A sort that names no table counts against the statement's table only when the statement reads exactly one (`QueryReport.tableOf`). The JSON, Markdown and HTML counts now agree.
- `SchemaColumn.boolean` detects drift's `CHECK ("col" IN (0, 1))` and `BOOLEAN` types, so candidates on such columns are marked low value although drift binds them as `?`.
- HTML: edges get separate lanes around the cards, with a dot at the child column and one shared arrowhead per parent column. The "No joins" label is gone, and there is more room between cards.
- Encrypted files in `schema` and `explain`: `--key-env`, `--key`, `--hex-key`, `--cipher` and `--legacy`, sent as pragmas before anything else.
  - Needs a sqlite3mc build. Without one, a key exits with code 65 and never falls back to an unkeyed open.
  - A wrong key, a wrong cipher or no database exits with code 65 and a one-line message. The key is never printed.
  - SQLCipher 4 files open with `--cipher sqlcipher --legacy 4`.
  - `explain --with-index` now copies only the schema and `sqlite_stat1` into memory, never rows.
  - `tool/check_encryption.sh` and a CI job run the tests on a sqlite3mc build.
- Review fixes:
  - Batches (`db.batch`) are checked, and their `INSERT`s recorded.
  - A statement first run from test code is checked again when app code runs it, so `--fail` sees the app's query.
  - An error thrown by `onIssue` or `onQuery` goes to the zone and never stops the query.
  - `--allow-tables` also drops a sort on an allowed table.
  - Suggested `CREATE INDEX` statements quote names that need it, such as keywords.
  - `explain --with-index` works on schemas with FTS5 tables, and `explain` refuses more than one statement.
  - An unreadable report or schema file, and a bad `--link` in any format, exit with code 65. Output that cannot be written exits with 73.
  - The HTML page lists a statement once with a baseline, and issues the baseline accepts no longer colour tables. The test toggle keeps an open file panel.
  - `BETWEEN 0 AND 10` no longer marks a column as boolean.
  - `INSERT`s are reported as `insertStatements`, apart from `cleanStatements`.
- Works with drift 2.34 and later and sqlite3 3.3 and later.
