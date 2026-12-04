# drift_query_doctor: research and plan

Goal: in debug builds and tests, find drift queries that scan whole tables, sort with a temp B-tree or need an automatic index, before real data makes them slow.

## Findings

### Hook point: drift already has one
drift 2.x ships `QueryInterceptor` (`package:drift/drift.dart`). Two ways to attach it:

- `executor.interceptWith(interceptor)` wraps the executor when the database is opened. It covers every query for the lifetime of the db, including transactions (the wrapper is "sticky").
- `db.runWithInterceptor(() async { ... }, interceptor: i)` scopes the interceptor to one block. This is exactly what `expectNoFullScans(db, () async { ... })` needs, with no change to how the app opens its database.

Override `runSelect` (and optionally `runUpdate` / `runDelete`, whose `WHERE` clauses can scan too). Inside, run `EXPLAIN QUERY PLAN <sql>` with the same args on the same inner executor, then the real query.

### What EXPLAIN QUERY PLAN returns (sqlite 3.54, checked locally)
Rows of `(id, parent, notused, detail)`. Only `detail` matters; `notused` is not a stable cost.

| Query | detail |
|---|---|
| `SELECT * FROM a` | `SCAN a` |
| `WHERE id = ?` | `SEARCH a USING INTEGER PRIMARY KEY (rowid=?)` |
| `WHERE cat = ?` (indexed) | `SEARCH a USING INDEX a_cat (cat=?)` |
| `WHERE name = ?` (no index) | `SCAN a` |
| `ORDER BY name` | `SCAN a` + `USE TEMP B-TREE FOR ORDER BY` |
| join on unindexed column | `SCAN b` + `SEARCH a USING ...` |

Other forms to parse: `SCAN a USING COVERING INDEX x` (usually fine), `SEARCH a USING AUTOMATIC COVERING INDEX (...)`, `USE TEMP B-TREE FOR GROUP BY / DISTINCT`, `SCAN CONSTANT ROW`, `CO-ROUTINE`, `MATERIALIZE`, `SCAN <subquery alias>`.

### Pitfalls
- **A scan is not always a bug.** `SELECT * FROM t` with no `WHERE` must scan; so must one side of most joins. The rule should be: flag `SCAN <real table>` only when the query filters, joins or orders on it, or let the allowlist and a "max rows" heuristic handle it. Start strict and add rules as false positives appear.
- **Table names vs. aliases.** drift aliases tables in joins (`"t0"`), and `detail` shows only the alias (`SCAN t1`, never `SCAN b AS t1`). `PlanAnalyzer.analyze(rows, sql:)` maps aliases back from the SQL's `FROM`/`JOIN` clauses; CTE and `FROM (subquery)` names come from earlier `MATERIALIZE`/`CO-ROUTINE` rows and are skipped.
- **Plans depend on data.** Without `ANALYZE` (sqlite_stat1), the planner guesses. Tests on empty in-memory dbs can give different plans than devices. Document this; optionally run `ANALYZE` in the test helper.
- **Cost.** EXPLAIN on every query doubles round trips. Cache by SQL string: report each distinct statement once.
- **Release builds.** Wrapper must be a no-op: guard with `assert(() { ...; return true; }())` or `const bool.fromEnvironment('dart.vm.product')`. Pure Dart, so no `kDebugMode`.
- **Non-sqlite backends.** drift can run on Postgres; check `executor.dialect == SqlDialect.sqlite` and skip otherwise.
- **Isolates / web.** With `DriftIsolate` or web workers, the interceptor must sit on the client-side executor; it still works because EXPLAIN goes through the same channel.
- **Call site.** `StackTrace.current` in the interceptor gives the stack; trim drift's frames to show the app's line. Capture it in a non-`async` method: inside an `async` function the VM shows the awaiter chain, which ends in drift and loses the app's frames.

### Prior art
[saropa_drift_advisor](https://pub.dev/packages/saropa_drift_advisor) is a debug HTTP server and VS Code extension that can explain a plan on demand. Nothing on pub.dev checks every query automatically or fails a test on a full scan. That is the gap.

## MVP scope

1. `QueryDoctor` (a `QueryInterceptor`)
   - `runSelect` / `runUpdate` / `runDelete` / `runBatched`: explain once per distinct SQL, classify, report, then run the query. A statement only test code ran is checked again the first time app code runs it.
   - `QueryDoctorOptions`: which checks are on, `allowTables` (small lookup tables), `onIssue` callback (default: `print` a warning with SQL, plan and call site).
2. `PlanAnalyzer`: pure function `List<PlanRow> -> List<QueryIssue>`. No db needed, so it is easy to unit-test with recorded plans.
3. Public API
   - `executor.withQueryDoctor([options])`: extension, no-op in release.
   - `expectNoFullScans(db, () async { ... }, {allowTables})`: uses `runWithInterceptor`, collects issues, fails with the offending SQL and plan.
4. Tests: an in-memory drift db (`NativeDatabase.memory()`) with indexed and unindexed tables, joins, ORDER BY, transactions and `customSelect`.

## Schema map: for developers and agents
Every output is plain text first, so agents can read it without a UI.

- Read tables, columns, primary keys, indexes and foreign keys at runtime from `sqlite_schema`, `PRAGMA table_info`, `PRAGMA index_list` and `PRAGMA foreign_key_list`. This also covers tables made with `customStatement`, which drift's generated code would miss.
- `SchemaMap.toMermaid()`: an `erDiagram` that GitHub and IDEs draw as a diagram.
- `SchemaMap.toJson()`: a stable shape for agents and tools.
- `QueryDoctorReport.toMarkdown()`: the diagram, issues grouped by table, and suggested `CREATE INDEX` statements, written to a file such as `QUERY_DOCTOR.md`.
- Mark tables that have issues next to the diagram.

## Later
- DevTools extension tab listing queries by count and issues, with suggested `CREATE INDEX` statements.
- Optional `ANALYZE` with seeded fake data for more realistic plans.

## Order of work
1. ~~`PlanAnalyzer` + unit tests from recorded plans.~~ Done: fixtures in `test/fixtures/plans.json`, re-record with `dart run tool/record_plans.dart`.
2. ~~`QueryDoctor` interceptor + integration tests on an in-memory db.~~ Done.
3. ~~`expectNoFullScans`.~~ Done; throws `QueryDoctorFailure`, so no runtime dependency on `package:test`.
4. ~~Example app, README.~~ Done; `dart pub publish --dry-run` passes, publishing is manual (item 11).
5. ~~Schema map: Mermaid, JSON, markdown report.~~ Done, with index suggestions from automatic-index plans and from `WHERE` / `ORDER BY`.
6. ~~Try it in a real app with a customSelect-heavy schema.~~ Done on a real Flutter app; its findings shaped the floor, call sites, collector and suggestions.
7. ~~CLI for people, CI and agents~~: `report` (gate, baseline), `schema` and `explain` on a `.sqlite` file, JSON with `version`.
8. ~~HTML diagram~~: a deterministic layout in Dart (`lib/src/html/schema_layout.dart`, tested for overlap, distance and aspect ratio), an inline-JS page (`html_diagram.dart`, `html_assets.dart`) with a report overlay and a Code → tables view. `recordAll` / `onQuery` record clean statements.
9. ~~Second trial feedback~~: app-first counting, recorded `INSERT`s, better candidates, `skipFrames`, `explain --with-index`, and a key for the page.
10. ~~Encrypted files~~ in `schema` and `explain` (sqlite3mc, SQLCipher 4 via `--cipher sqlcipher --legacy 4`), tested by `tool/check_encryption.sh`.
11. ~~Review pass~~: batches checked, app call sites win over test ones, callback errors never break a query, quoted index names, FTS5 schemas in `explain --with-index`, exit codes for bad files (65) and unwritable output (73), `insertStatements` apart from `cleanStatements`.
12. Next: first pub.dev release (0.0.1), then an in-app viewer.

## Sources
- SQLite, [EXPLAIN QUERY PLAN](https://sqlite.org/eqp.html): output format, SCAN vs. SEARCH, temp B-trees.
- SQLite, [profiling](https://www.sqlite.org/profile.html): example of `AUTOMATIC COVERING INDEX`.
- [dbschema.com: SQLite explain plan](https://dbschema.com/blog/sqlite/explain-plan/): covering index vs. `USING INDEX`.
- drift source, `lib/src/runtime/executor/interceptor.dart` (`QueryInterceptor`, `interceptWith`) and `lib/src/runtime/api/connection_user.dart` (`runWithInterceptor`), drift 2.35.4.
- Prior art: [saropa_drift_advisor](https://pub.dev/packages/saropa_drift_advisor).
- Local check: `dart run tool/record_plans.dart` re-records the plans in `test/fixtures/plans.json`.
