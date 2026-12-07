# drift_query_doctor

Finds [drift](https://pub.dev/packages/drift) queries that scan whole tables, sort without an index or make sqlite build a throwaway index, before real data makes them slow. It also maps your schema as a diagram.

Use it by hand while you develop, as a gate in CI, or from an AI coding agent. Every output is plain text (Markdown, Mermaid or JSON), plus one optional HTML page with an interactive diagram that opens offline.

| Issue | sqlite plan row | Usual fix |
|---|---|---|
| `fullScan` | `SCAN items` | An index on the filtered or joined column |
| `tempBTree` | `USE TEMP B-TREE FOR ORDER BY` | An index that matches the `ORDER BY` / `GROUP BY` |
| `automaticIndex` | `SEARCH tags USING AUTOMATIC COVERING INDEX (label=?)` | The index sqlite built, made permanent |

## How it works

There's no AI and no guessing. The package asks sqlite itself:

1. It plugs into drift's `QueryInterceptor`, so it sees the exact SQL drift sends at runtime, including query-builder joins, `customSelect` and stream queries.
2. Before each new statement runs, it calls `EXPLAIN QUERY PLAN` with the same SQL and arguments, once per distinct statement.
3. It turns sqlite's plan into issues, finds the line of your code that ran the query, and suggests indexes.
4. The schema is read from the live database with `PRAGMA table_info`, `index_list` and `foreign_key_list`.

An agent reading your Dart code can't see what SQL drift generates or what sqlite's planner decides. This package records both during a real run, the same way every time, and leaves files that people, pipelines and agents can read.

## What runs where

| Job | Needs | Tool |
|---|---|---|
| Watch queries while you use the app | A debug build of the app | `withQueryDoctor()` |
| Fail a test on a slow query | Your tests | `stream.traced()` | Extension on `Stream`: gives a drift `watch()` query the line that created it as its call site |
| `expectNoFullScans()` |
| Record every issue in a test run | Your tests | `QueryReportCollector` |
| Merge, gate CI, write a report | Only the recorded files | `drift_query_doctor report` |
| Draw the schema | Only a `.sqlite` file | `drift_query_doctor schema` |
| Explore schema and issues in a browser | Recorded files or a `.sqlite` file | `report -f html`, `schema -f html` |
| Check one statement, try an index | Only a `.sqlite` file | `drift_query_doctor explain` |
| The same for an encrypted file | The file, its key and a sqlite3mc build | `--key-env VAR` |

Checking queries needs your code to run, because drift builds its SQL at runtime. Everything after that works on files, without building the app.

## Install

| You want | Add it to |
|---|---|
| Tests, CI and the command line | `dev_dependencies` |
| Warnings in the running app | `dependencies` |

`dev_dependencies` are visible to `test/`, `tool/` and the command line, never to `lib/`. To call `withQueryDoctor` from app code, add it as a normal dependency. It costs nothing in release: with asserts off, as in release and profile builds, `withQueryDoctor` returns the executor unchanged.

```yaml
dev_dependencies:
  drift_query_doctor: ^0.0.3
```

## By hand

### Watch queries in a debug build

```dart
import 'package:drift_query_doctor/drift_query_doctor.dart';

MyDatabase(
  NativeDatabase.createInBackground(file).withQueryDoctor(
    const QueryDoctorOptions(callSitePackage: 'my_app'),
  ),
);
```

Every distinct `SELECT`, `UPDATE` and `DELETE` is checked once, including those in transactions, batches and stream queries. A statement that only test code ran so far is checked again the first time app code runs it, so the app's line gets the credit. An error thrown by `onIssue` or `onQuery` goes to the zone's error handler and never stops the query. Issues are printed:

```text
[drift_query_doctor] fullScan on items, tempBTree
  SQL: SELECT * FROM "items" ORDER BY "title" ASC
  Plan:
    SCAN items
    USE TEMP B-TREE FOR ORDER BY
  At: ItemsRepository.sorted (package:my_app/items_repository.dart 42:7)
```

### Fail a test on a slow query

```dart
test('quick recipes use an index', () async {
  await expectNoFullScans(db, () => db.quickRecipes().get());
});
```

`expectNoFullScans` uses drift's `runWithInterceptor`, so the database needs no setup. It throws a `QueryDoctorFailure` listing each statement, its plan and the line that ran it.

### Record a whole test run

Each test file runs in its own isolate, so the collector writes one file per isolate into a shared directory. Put it in the helper that opens your test database:

```dart
import 'package:drift_query_doctor/collector.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';

final _collector = QueryReportCollector('build/query_doctor');

Future<AppDb> openTestDb() async {
  final db = AppDb(
    NativeDatabase.memory().withQueryDoctor(
      QueryDoctorOptions(callSitePackage: 'my_app', onIssue: _collector.add),
    ),
  );
  await _collector.addSchema(db); // optional: draws the schema in the report
  return db;
}
```

```sh
rm -rf build/query_doctor
flutter test                      # or: dart test
dart run drift_query_doctor report build/query_doctor -o QUERY_DOCTOR.md
```

`QUERY_DOCTOR.md` holds a Mermaid diagram of the schema, the issues grouped by table and suggested `CREATE INDEX` statements. Statements are merged by SQL, so a query that 50 tests run shows up once.

To see which code reads which table, not only the problems, record clean statements too: pass `onQuery` instead of `onIssue`, and `recordAll: true`. `INSERT` statements are recorded then as well, without a plan, so the report can tell a table nothing read (`tablesNotChecked`) from one that only saw writes (`tablesOnlyWritten`):

```dart
final _collector = QueryReportCollector('build/query_doctor', recordAll: true);
// ...
QueryDoctorOptions(callSitePackage: 'my_app', onQuery: _collector.add)
```

### Explore it in a browser

```sh
dart run drift_query_doctor report build/query_doctor -o query_doctor.html
open query_doctor.html            # or double-click it; no server needed
```

One self-contained file: CSS, script and data are inline, with no CDN and no network, so it opens from `file://` and can be attached to a CI run.

- **Schema.** The most-joined table sits in the middle, with the tables that join it around it. Tables without joins are packed in a grid next to them. The same schema always draws the same way. Edges run around the cards from the joined column (a dot) to the parent's column (an arrow). Edges to the same column share one arrowhead. Hover an edge to see it and highlight both columns. Foreign keys are solid lines, `--link` joins are dashed. Index names are in the tooltips and the side panel.
- **Issues.** A table's border shows the worst issue an app statement has on it: full scan, temp B-tree sort or automatic index. Green means it was read cleanly, dashed means only writes were seen, and grey means no checked statement touched it. Shaded rows are the columns of a suggested index. The expandable **Key** explains every mark. Click a table to open its columns, indexes and every statement that touched it, with SQL, plan, call site, issue kinds and the suggested `CREATE INDEX`.
- **App first.** Statements run from test code are listed with a `test` tag but don't colour tables or count, so a scan in a test helper doesn't flag a table. Tick "Include test/ call sites" to count them.
- **Code → tables.** Dart files that ran queries on the left, tables on the right, each edge coloured clean or by its worst issue. This needs `recordAll: true`, which records clean statements too.
- **Controls.** Zoom with `+` / `−`, the mouse wheel or a pinch. Fit to screen (also the view on open) or 100%. Drag to pan, drag a table to move it, search to jump to a table, save the view as SVG, and switch light or dark. `#table=steps` in the URL opens that table's panel; `#code` opens the Code → tables view.

### Look at a database from a device

```sh
adb exec-out run-as com.example.app cat databases/app.sqlite > app.sqlite
dart run drift_query_doctor schema app.sqlite -f markdown -o SCHEMA.md
dart run drift_query_doctor schema app.sqlite -o schema.html   # interactive diagram
dart run drift_query_doctor explain app.sqlite 'SELECT * FROM steps WHERE recipe_id = ? ORDER BY position'
# Try an index without touching the file: the plan before and after.
dart run drift_query_doctor explain app.sqlite 'SELECT * FROM steps WHERE recipe_id = ?' \
  --with-index 'CREATE INDEX steps_recipe_id ON steps (recipe_id)' --fail
```

The Mermaid diagram is drawn by GitHub and by the VS Code Markdown preview. It marks `PK` and `FK` columns and leaves index names out, so the boxes stay narrow. The JSON and the HTML page list the indexes. Tables that join by convention, without a foreign key, can be connected with `--link steps.recipe_id=recipes.id`. They are drawn as dashed lines.

## Encrypted databases

**Tests and debug builds need nothing.** `withQueryDoctor()` and `QueryReportCollector` use the app's own connection, after the app has set its key, so they work the same with SQLite3MultipleCiphers or SQLCipher.

**The `schema` and `explain` commands** open the file themselves, so they need a sqlite with encryption. They use the sqlite of the package you run them from. If your app already uses `package:sqlite3` with SQLite3MultipleCiphers, as drift's encryption guide sets up, run the commands from the app and there is nothing to add. Otherwise add this to the app's `pubspec.yaml` (in a pub workspace, the root one):

```yaml
hooks:
  user_defines:
    sqlite3:
      source: sqlite3mc
```

Without it, a key makes the command exit with code 65 and say so. It never falls back to opening the file without the key.

**Pass the key through an environment variable**, so it stays out of your shell history:

```sh
read -rs QD_KEY && export QD_KEY   # type or paste the key; it is not echoed
dart run drift_query_doctor schema app.sqlite --key-env QD_KEY -o schema.html
dart run drift_query_doctor explain app.sqlite 'SELECT * FROM steps WHERE recipe_id = ?' \
  --key-env QD_KEY --with-index 'CREATE INDEX steps_recipe_id ON steps (recipe_id)'
```

`--key <passphrase>` and `--hex-key <hex>` work too, but they end up in your shell history. The key is never printed: not in output, not in JSON, not in error messages.

**Ciphers.** The default is SQLite3MultipleCiphers' own (ChaCha20), which drift's guide uses. For other files, name the cipher; it is sent as `PRAGMA cipher` (and `PRAGMA legacy`) before `PRAGMA key`:

| The app uses | Options |
|---|---|
| `sqlite3` with `source: sqlite3mc` | none |
| `sqlcipher_flutter_libs`, or `source: sqlcipher` (SQLCipher 4) | `--cipher sqlcipher --legacy 4` |
| SQLCipher 3 | `--cipher sqlcipher --legacy 3` |
| another sqlite3mc cipher | `--cipher aes256cbc`, `chacha20`, `aes128cbc`, `rc4`, `ascon128` or `aegis` |

A wrong key, a wrong cipher or a missing key exits with code 65 and `Could not open <file>: wrong key, wrong cipher, or not a database`.

**A copy from a device.** Copy the file with the app closed, or copy its `-wal` file next to it too, so recent writes are included:

```sh
adb exec-out run-as com.example.app cat databases/app.sqlite > app.sqlite
adb exec-out run-as com.example.app cat databases/app.sqlite-wal > app.sqlite-wal
```

The key is wherever the app keeps it, for example in `flutter_secure_storage` or your debug configuration. Put it in the environment variable as above, and keep both the copy and the key out of the repository.

`explain --with-index` doesn't copy the file. It rebuilds the schema and planner statistics (`sqlite_stat1`) in a plain in-memory database and runs the statements there. Plans depend only on those, so no rows are copied and nothing decrypted is written. (SQLite3MultipleCiphers doesn't allow the backup API or `VACUUM INTO` from an encrypted file into memory.)

## In CI

The `report` command gates a pipeline. With `--fail` it exits with code 1 when there are issues. Only statements from app code count: a statement run only from test code (`test/`, `integration_test/`, `*_test.dart`) is listed apart and never fails the run. Add `--include-tests` to count those too. A baseline file lets an existing app turn the gate on today and fail only on new issues:

```sh
# Once, to accept today's issues. Commit the file.
dart run drift_query_doctor report build/query_doctor \
  --baseline query_doctor_baseline.json --update-baseline
```

```yaml
# .github/workflows/test.yaml
- run: flutter test
- run: >
    dart run drift_query_doctor report build/query_doctor
    --baseline query_doctor_baseline.json --fail
    --out build/QUERY_DOCTOR.md
- if: always()
  uses: actions/upload-artifact@v4
  with:
    name: query-doctor
    path: build/QUERY_DOCTOR.md
```

| Want | Pass |
|---|---|
| Report only, never fail | nothing (the default) |
| Fail on any issue | `--fail` |
| Fail only on new issues | `--fail --baseline FILE` |
| Fail only on full scans | `--fail --checks fullScan` |
| Ignore small lookup tables | `--allow-tables statuses --allow-tables countries` |

A missing report directory exits with code 66 instead of passing quietly, so a collector that never ran gets noticed.

When an issue is fixed, it simply disappears. When a change makes a new one acceptable, run `--update-baseline` again and commit the diff, so reviewers can see it.

## For AI agents

Every command has `--format json` (or `-f json`), writes data to stdout and diagnostics to stderr, and uses documented exit codes. A typical loop:

```sh
flutter test
dart run drift_query_doctor report build/query_doctor -f json > report.json
# read summary, newIssues and suggestedIndexes; add an index in a migration
dart run drift_query_doctor explain app.sqlite "<sql from the report>" \
  --with-index "<suggested CREATE INDEX>" -f json --fail   # before/after
```

`report -f json` returns:

```json
{
  "version": 1,
  "summary": {
    "newStatements": 1,
    "knownStatements": 0,
    "cleanStatements": 4,
    "insertStatements": 1,
    "testStatements": 0,
    "newIssuesByKind": {"fullScan": 1, "tempBTree": 1, "automaticIndex": 0},
    "tablesWithNewIssues": ["steps"],
    "suggestedIndexes": 1,
    "tables": 11,
    "tablesNotChecked": ["cookbooks", "preferences"],
    "tablesOnlyWritten": ["preferences"]
  },
  "newIssues": [
    {
      "sql": "SELECT * FROM \"steps\" WHERE \"recipe_id\" = ? ORDER BY \"position\";",
      "callSite": "StepsDao.forRecipe (package:my_app/steps_dao.dart 31:5)",
      "issues": [
        {"kind": "fullScan", "table": "steps", "detail": "SCAN steps"},
        {"kind": "tempBTree", "table": null, "detail": "USE TEMP B-TREE FOR ORDER BY"}
      ],
      "plan": [{"id": 2, "parent": 0, "detail": "SCAN steps"}, "..."]
    }
  ],
  "knownIssues": [],
  "cleanStatements": [
    {"sql": "SELECT * FROM \"recipes\" WHERE \"id\" = ?;", "callSite": "...", "tables": ["recipes"]}
  ],
  "insertStatements": [
    {"sql": "INSERT INTO \"preferences\" ...", "callSite": "...", "tables": ["preferences"]}
  ],
  "testStatements": [],
  "suggestedIndexes": [
    {
      "table": "steps",
      "columns": ["recipe_id", "position"],
      "candidate": true,
      "sql": "CREATE INDEX steps_recipe_id_position ON steps (recipe_id, position);"
    }
  ],
  "schema": {"tables": ["..."]}
}
```

`version` changes only when a field is removed or changes meaning. New fields can appear at any time.

## Command reference

```text
dart run drift_query_doctor report  <dir>        [options]
dart run drift_query_doctor schema  <db-file>    [options]
dart run drift_query_doctor explain <db-file> <sql|-> [options]
```

| Option | Commands | Meaning |
|---|---|---|
| `-o, --out FILE` | report, schema | Write to a file instead of stdout |
| `-f, --format` | all | report: `markdown`, `json` or `html`. schema: `mermaid`, `markdown`, `json` or `html`. Both default by the `--out` extension (`.json`, `.html`, `.md`), else Markdown / Mermaid. explain: `text` or `json` |
| `--fail` | report, explain | Exit 1 on (new) issues; with `--with-index`, on issues left after |
| `--include-tests` | report | Count statements run from test code; by default they are listed apart |
| `--with-index SQL` | explain | Apply a `CREATE INDEX` (repeatable) to an in-memory copy and show the plan before and after |
| `-b, --baseline FILE` | report | Accepted issues: listed apart, never fail |
| `--update-baseline` | report | Accept every current issue into `--baseline` |
| `--checks KIND` | report, explain | Only these kinds: `fullScan`, `tempBTree`, `automaticIndex` |
| `--allow-tables NAME` | report, explain | Tables that may be scanned; never given a suggested index |
| `--link A=B` | report, schema | Draw a join without a foreign key, e.g. `steps.recipe_id=recipes.id` |
| `--key-env VAR` | schema, explain | Passphrase of an encrypted file, read from an environment variable (preferred) |
| `--key`, `--hex-key` | schema, explain | Passphrase, or raw key as hex |
| `--cipher NAME`, `--legacy N` | schema, explain | Cipher of an encrypted file, e.g. `--cipher sqlcipher --legacy 4`; see [Encrypted databases](#encrypted-databases) |

`explain` binds every `?` to `NULL`. Pass `-` as the SQL to read it from stdin. Run `dart run drift_query_doctor help <command>` for details.

| Exit code | Meaning |
|---|---|
| 0 | Done; nothing to fail on |
| 1 | `--fail` and there are (new) issues |
| 64 | Bad arguments |
| 65 | Bad input: an unreadable report or schema file, baseline, SQL, more than one statement for `explain`, or a bad `--link` (in every format); a wrong key or cipher; a key but no encryption in sqlite |
| 66 | Input file or directory not found |
| 73 | `--out` or `--baseline` cannot be written |

## Dart API

| Name | What it is |
|---|---|
| `withQueryDoctor()` | Extension on drift's `QueryExecutor`: attach the doctor; does nothing in release |
| `queryDoctorEnabled` | Whether the doctor runs: true with asserts on, false in release and profile builds |
| `QueryDoctor`, `QueryDoctorOptions` | The interceptor and its options: `checks`, `allowTables`, `checkWrites`, `callSitePackage`, `skipFrames`, `onIssue`, `onQuery` (every statement, clean ones and `INSERT`s too), and `copyWith` |
| `expectNoFullScans()` | Run a block and throw `QueryDoctorFailure` on issues |
| `QueryReportCollector` | Records reports from every test isolate (`package:drift_query_doctor/collector.dart`, `dart:io` only); `recordAll` keeps clean statements |
| `QueryReport`, `QueryIssue`, `IssueKind` | One statement's issues, plan and call site |
| `QueryDoctorReport` | Markdown, JSON and HTML (`toHtml()`) report with `baseline`, `links`, `includeTests` and `allowTables` |
| `Baseline` | Accepted issues, read from and written to JSON |
| `SchemaMap` | Schema from a drift database or any sqlite connection; `toMermaid()`, `toJson()`, `toHtml()` |
| `IndexSuggestion` | Firm (from automatic indexes) and candidate (from `WHERE` / `ORDER BY`) indexes |
| `PlanAnalyzer` | The pure function from plan rows to issues |

See the [API docs](https://pub.dev/documentation/drift_query_doctor/latest/) and the [example](example/drift_query_doctor_example.dart).

## Call sites

`At:` names the first stack frame outside drift, this package and the test frameworks (`stack_trace`, `matcher`, `test_api`, `test`, `flutter_test`). It works under `flutter_test`, which runs tests inside `Chain.capture`. Set `callSitePackage` to your app's package name, and the first frame from your own code wins, even when a shared helper ran the query. Frames whose location contains a `skipFrames` entry are passed over too, e.g. `skipFrames: ['test/helpers/database/']` for a helper that only opens the database.

The statements `QueryReportCollector.addSchema` runs to read the schema are never checked or recorded. Wrap your own setup queries in `QueryDoctor.unchecked(() async { ... })` for the same effect.

A call site under `test/`, `integration_test/` or in a `*_test.dart` file makes the statement a test statement. Reports count app statements only unless told otherwise. When the same SQL ran from both, the app call site wins.

### Stream queries

drift runs a `watch()` query from its stream store: when the stream is listened to, and again after every change to the tables it reads. No app code is on the stack then, so such a statement is marked as a stream query (`QueryReport.isStream`, `callSiteKind: "stream"` in JSON) and reports say "Stream query (drift re-runs it after table changes)" instead of an empty call site.

To see the line that created the stream, add `.traced()`:

```dart
Stream<List<Recipe>> watchRecipes() => select(recipes).watch().traced();
```

The doctor then names that line, and keeps it for later runs of the same SQL. `traced()` returns the stream unchanged until a `QueryDoctor` exists, so it costs nothing in release builds.

## Suggested indexes

- **Firm:** for an automatic index, the plan names the columns sqlite indexed.
- **Candidate:** for a full scan or a sort, the columns are read from the SQL: the `=`, `IN` and `IS` columns of a simple `WHERE`, then the `ORDER BY` columns. A `WHERE` with `OR`, a function call, a join or a subquery gives no candidate. Check how selective the columns are before adding one.

One statement gives at most one index per table: when sqlite built an automatic index, that one wins. Across statements, an index whose columns start a longer suggestion is merged into it.

A sort (`USE TEMP B-TREE`) names no table. It counts against the statement's table when the statement reads exactly one, and against no table otherwise. The JSON, the Markdown and the HTML page all count it this way, so their "tables flagged" numbers agree.

Nothing is suggested for tables in `--allow-tables`, or for issues that only test code has. A candidate is marked **low value** and ranked last when it is probably not worth an index: a column compared to `0`, `1`, `TRUE` or `FALSE`, used bare as a boolean (`WHERE "done"`), or a boolean column in the schema, or the only column of a tiny table (a primary key plus one column). Drift binds booleans as `?`, so the SQL can't tell. The schema can: drift declares every `BoolColumn` with `CHECK ("col" IN (0, 1))`, and `SchemaColumn.boolean` reads that check (or a `BOOLEAN` type). The HTML page shows such columns as `bool`.

Suggestions an existing index already covers are left out.

## Things to know

- **Plans depend on data.** Without `ANALYZE` statistics sqlite guesses, so an empty test database can plan differently from a device. Treat a clean run as a good sign, not a proof. `explain` on a copy of a real database gives the device's view.
- **A scan is not always a bug.** The doctor is strict: `SELECT * FROM t` with no `WHERE` is reported too. Allow small tables instead of loosening the checks.
- **Only your tables.** Reads of sqlite's own tables (`sqlite_master`, `pragma_*`) are ignored, and so are other doctors' `EXPLAIN` statements when two are attached.
- **sqlite only.** Other drift dialects are skipped.

## Development

```sh
dart test                        # latest allowed versions
./tool/check_downgrade.sh        # lowest allowed versions
./tool/check_encryption.sh       # encrypted files, on a sqlite3mc build
dart run tool/record_plans.dart  # re-record plans for PlanAnalyzer tests
```
