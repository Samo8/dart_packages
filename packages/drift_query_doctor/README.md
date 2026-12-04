# drift_query_doctor

Finds [drift](https://pub.dev/packages/drift) queries that scan whole tables, sort without an index or make sqlite build a throwaway index, in debug builds and tests, before real data makes them slow.

It runs `EXPLAIN QUERY PLAN` once for each distinct SQL statement and reports:

| Issue | Plan row | Usual fix |
|---|---|---|
| `fullScan` | `SCAN items` | An index on the filtered or joined column |
| `tempBTree` | `USE TEMP B-TREE FOR ORDER BY` | An index that matches the `ORDER BY` / `GROUP BY` |
| `automaticIndex` | `SEARCH tags USING AUTOMATIC COVERING INDEX (label=?)` | The index sqlite built, made permanent |

Pure Dart: works with drift 2.34 and later, in Flutter apps, CLI tools and tests.

## Pick a setup

| You want | Dependency | Use |
|---|---|---|
| Tests that fail on a full scan, a report of every issue a test run hits | `dev_dependencies` | `expectNoFullScans`, `QueryReportCollector` in a test helper, `dart run drift_query_doctor:report` |
| Warnings in the running app while you develop | `dependencies` | `withQueryDoctor()` where the app opens its database |

`dev_dependencies` are only visible to `test/` and tools, never to `lib/`. To call `withQueryDoctor` from app code, add a normal dependency. It costs nothing in release: with asserts off, which is the case in release and profile builds, `withQueryDoctor` returns the executor unchanged.

### Tests and tools only

```yaml
dev_dependencies:
  drift_query_doctor: ^0.0.1
```

Fail a test on a full scan:

```dart
import 'package:drift_query_doctor/drift_query_doctor.dart';

test('quick recipes use an index', () async {
  await expectNoFullScans(db, () => db.quickRecipes().get());
});
```

`expectNoFullScans` uses drift's `runWithInterceptor`, so the database needs no setup. It throws a `QueryDoctorFailure` that lists each statement, its plan and the line that ran it. Use `allowTables: {'statuses'}` for small lookup tables and `checks:` to narrow which issues fail.

Collect every issue across a whole test run. Each test file runs in its own isolate, so the collector writes one file per isolate into a shared directory:

```dart
// test/helpers/database.dart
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

Then merge the results:

```sh
rm -rf build/query_doctor
flutter test   # or dart test
dart run drift_query_doctor:report build/query_doctor --out QUERY_DOCTOR.md
```

`--out` writes JSON when the file ends in `.json`, otherwise Markdown. Statements are merged by SQL, so a query that 50 tests run shows up once.

### In the app, debug builds only

```yaml
dependencies:
  drift_query_doctor: ^0.0.1
```

```dart
MyDatabase(
  NativeDatabase.createInBackground(file).withQueryDoctor(
    const QueryDoctorOptions(callSitePackage: 'my_app'),
  ),
);
```

Every distinct `SELECT`, `UPDATE` and `DELETE` is checked once, including those in transactions, stream queries and `customSelect`. Issues are printed:

```text
[drift_query_doctor] fullScan on items, tempBTree
  SQL: SELECT * FROM "items" ORDER BY "title" ASC
  Plan:
    SCAN items
    USE TEMP B-TREE FOR ORDER BY
  At: ItemsRepository.sorted (package:my_app/items_repository.dart 42:7)
```

Pass `onIssue:` to log elsewhere, or attach a `QueryDoctor` with `interceptWith` and read `doctor.reports` later.

## Call sites

`At:` is the first stack frame outside drift, this package and the test frameworks (`stack_trace`, `matcher`, `test_api`, `test`, `flutter_test`). It works under `flutter_test`, which runs tests inside `Chain.capture`. Set `callSitePackage` to your app's package name, and the first frame from your own code wins, even when a shared helper ran the query.

## Schema map and report

Plain text first, so agents and code review can read it:

```dart
final report = QueryDoctorReport(
  schema: await SchemaMap.read(db),
  reports: doctor.reports,
  links: {'steps.recipe_id': 'recipes.id'},
);
File('QUERY_DOCTOR.md').writeAsStringSync(report.toMarkdown());
```

- `SchemaMap.toMermaid()`: an `erDiagram` with primary keys, foreign keys and the indexes on each column. GitHub and most IDEs draw it. The schema is read from the live database, so tables made with `customStatement` are included.
- `links`: tables that join by convention, without a declared foreign key, are drawn as dashed relations. Without them, such a schema is a set of unconnected boxes. The report command takes them as `--link steps.recipe_id=recipes.id`.
- `toMarkdown()`: the diagram, issues grouped by table and suggested indexes.
- `toJson()`: stable shapes for tools. `QueryReport.fromJson` and `SchemaMap.fromJson` read them back.

### Suggested indexes

- **Firm:** for an automatic index, the plan names the columns sqlite indexed.
- **Candidate:** for a full scan or a sort, the columns are read from the SQL: the `=`, `IN` and `IS` columns of a simple `WHERE`, then the `ORDER BY` columns. `WHERE "recipe_id" = ? ORDER BY "created_at"` gives `CREATE INDEX steps_recipe_id_created_at ON steps (recipe_id, created_at)`. A `WHERE` with `OR`, a function call, a join or a subquery gives no candidate. Check how selective the columns are before adding one.

Suggestions an existing index already covers are left out.

## Things to know

- **Plans depend on data.** Without `ANALYZE` statistics sqlite guesses, so an empty test database can plan differently from a device. Treat a clean test as a good sign, not a proof.
- **A scan is not always a bug.** The doctor is strict: `SELECT * FROM t` with no `WHERE` is reported too. Allow small tables instead of loosening the checks.
- **Only your tables.** Reads of sqlite's own tables (`sqlite_master`, `pragma_*`) are ignored, and so are other doctors' `EXPLAIN` statements when two are attached.
- **sqlite only.** Other dialects are skipped.

See the [example](example/drift_query_doctor_example.dart) for a runnable demo.

## Development

```sh
dart test                       # latest allowed versions
./tool/check_downgrade.sh       # lowest allowed versions
dart run tool/record_plans.dart # re-record plans for PlanAnalyzer tests
```
