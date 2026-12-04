# drift_query_doctor

Finds [drift](https://pub.dev/packages/drift) queries that scan whole tables, sort without an index or make sqlite build a throwaway index, in debug builds and tests, before real data makes them slow.

It runs `EXPLAIN QUERY PLAN` once for each distinct SQL statement and reports:

| Issue | Plan row | Usual fix |
|---|---|---|
| `fullScan` | `SCAN items` | An index on the filtered or joined column |
| `tempBTree` | `USE TEMP B-TREE FOR ORDER BY` | An index that matches the `ORDER BY` / `GROUP BY` |
| `automaticIndex` | `SEARCH tags USING AUTOMATIC COVERING INDEX (label=?)` | The index sqlite built, made permanent |

Pure Dart: works in Flutter apps, CLI tools and `dart test`.

## Fail a test on a full scan

```dart
import 'package:drift_query_doctor/drift_query_doctor.dart';

test('quick recipes use an index', () async {
  await expectNoFullScans(db, () => db.quickRecipes().get());
});
```

`expectNoFullScans` uses drift's `runWithInterceptor`, so the database needs no setup. It throws a `QueryDoctorFailure` that lists each statement, its plan and the line that ran it. Use `allowTables: {'statuses'}` for small lookup tables and `checks:` to narrow which issues fail.

## Warn in debug builds

```dart
MyDatabase(NativeDatabase.createInBackground(file).withQueryDoctor());
```

Every distinct `SELECT`, `UPDATE` and `DELETE` is checked once, including those in transactions, stream queries and `customSelect`. Issues are printed:

```text
[drift_query_doctor] fullScan on items, tempBTree
  SQL: SELECT * FROM "items" ORDER BY "title" ASC
  Plan:
    SCAN items
    USE TEMP B-TREE FOR ORDER BY
  At: ItemsRepository.sorted (package:app/items_repository.dart:42:7)
```

`withQueryDoctor` returns the executor unchanged when asserts are off, so release and profile builds pay nothing. Pass `QueryDoctorOptions(onIssue: ...)` to log elsewhere, or use `QueryDoctor` with `interceptWith` to read `doctor.reports` later.

## Schema map and report

Plain text first, so agents and code review can read it:

```dart
final report = QueryDoctorReport(
  schema: await SchemaMap.read(db),
  reports: doctor.reports,
);
File('QUERY_DOCTOR.md').writeAsStringSync(report.toMarkdown());
```

- `SchemaMap.toMermaid()`: an `erDiagram` with primary keys, foreign keys and the indexes on each column. GitHub and most IDEs draw it.
- `SchemaMap.toJson()` and `QueryDoctorReport.toJson()`: stable shapes for tools.
- `toMarkdown()`: the diagram, issues grouped by table and suggested `CREATE INDEX` statements.

The schema is read from the live database, so tables made with `customStatement` are included.

## Things to know

- **Plans depend on data.** Without `ANALYZE` statistics sqlite guesses, so an empty test database can plan differently from a device. Treat a clean test as a good sign, not a proof.
- **A scan is not always a bug.** The doctor is strict: `SELECT * FROM t` with no `WHERE` is reported too. Allow small tables instead of loosening the checks.
- **sqlite only.** Other dialects are skipped.
- **Call sites** are read from Dart VM stack traces. On the web the `At:` line is left out.

See the [example](example/drift_query_doctor_example.dart) for a runnable demo.
