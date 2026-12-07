import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:drift_query_doctor_flutter/src/inspector.dart'
    show attachInspector;
import 'package:flutter_test/flutter_test.dart';

import 'support/recipe_db.dart';

const _byTitle = 'SELECT * FROM recipes WHERE title = ?';
const _byRecipe = 'SELECT * FROM steps WHERE recipe_id = ?';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late QueryDoctorInspector inspector;
  late RecipeDb db;
  late List<QueryReport> issues, queries;

  setUp(() {
    inspector = QueryDoctorInspector(
      store: InspectorStore(throttle: Duration.zero),
    );
    issues = [];
    queries = [];
    db = RecipeDb(
      NativeDatabase.memory().withQueryDoctorInspector(
        QueryDoctorOptions(onIssue: issues.add, onQuery: queries.add),
        inspector,
      ),
    );
  });

  tearDown(() => db.close());

  test('records every run with its count and time', () async {
    await db.addRecipe('Lentil soup', 40);
    for (var i = 0; i < 3; i++) {
      await db.recipesNamed('Lentil soup');
    }
    final entry = inspector.store[_byTitle]!;
    expect(entry.runs, 3);
    expect(entry.maxTime, greaterThan(Duration.zero));
    expect(inspector.store.runs.first.sql, _byTitle);
    expect(inspector.store.runs.first.rows, 1);
    expect(inspector.store.runs.first.kind, RunKind.select);
  });

  test("attaches the doctor's report, with issues or clean", () async {
    await db.recipesNamed('Flatbread');
    await db.stepsOf(1);
    final scan = inspector.store[_byTitle]!;
    expect(scan.hasIssues, isTrue);
    expect(scan.report!.issues.single.kind, IssueKind.fullScan);
    // The app's line, not the recorder's.
    expect(scan.report!.callSite, contains('recipe_db.dart'));
    final clean = inspector.store[_byRecipe]!;
    expect(clean.report, isNotNull);
    expect(clean.hasIssues, isFalse);
  });

  test("never records the doctor's own EXPLAIN statements", () async {
    await db.recipesNamed('Flatbread');
    expect(
      inspector.store.runs.where((r) => r.sql.startsWith('EXPLAIN')),
      isEmpty,
    );
    expect(
      inspector.store.statements.where((e) => e.sql.startsWith('EXPLAIN')),
      isEmpty,
    );
  });

  test("still calls the app's own onIssue and onQuery", () async {
    await db.recipesNamed('Flatbread');
    await db.stepsOf(1);
    expect(issues.map((r) => r.sql), [_byTitle]);
    expect(queries.map((r) => r.sql), containsAll([_byTitle, _byRecipe]));
  });

  test('records failed runs with their error', () async {
    await expectLater(
      db.customSelect('SELECT * FROM pantry').get(),
      throwsA(anything),
    );
    final run = inspector.store.runs.first;
    expect(run.sql, 'SELECT * FROM pantry');
    expect(run.error, isNotNull);
    expect(inspector.store['SELECT * FROM pantry']!.errors, 1);
  });

  test('records each statement of a batch', () async {
    await db.batch((b) {
      b.customStatement('INSERT INTO recipes (title, minutes) VALUES (?, ?)', [
        'Pancakes',
        20,
      ]);
      b.customStatement('UPDATE recipes SET minutes = ? WHERE id = ?', [25, 1]);
    });
    final batch = inspector.store.runs.where((r) => r.kind == RunKind.batch);
    expect(batch.map((r) => r.sql), [
      'UPDATE recipes SET minutes = ? WHERE id = ?',
      'INSERT INTO recipes (title, minutes) VALUES (?, ?)',
    ]);
  });

  test('clear makes the doctor check statements again', () async {
    await db.recipesNamed('Flatbread');
    inspector.store.clear();
    expect(inspector.store.statements, isEmpty);
    await db.recipesNamed('Flatbread');
    expect(inspector.store[_byTitle]!.report, isNotNull);
    expect(issues, hasLength(2));
  });

  test('when disabled, returns the executor unchanged', () {
    final executor = NativeDatabase.memory();
    final other = QueryDoctorInspector();
    expect(
      attachInspector(
        executor,
        const QueryDoctorOptions(),
        other,
        enabled: false,
      ),
      same(executor),
    );
    expect(other.isAttached, isFalse);
    executor.close();
  });

  test('uses QueryDoctorInspector.instance by default', () async {
    final db = RecipeDb(NativeDatabase.memory().withQueryDoctorInspector());
    addTearDown(db.close);
    await db.customSelect('SELECT 1 AS one').get();
    expect(QueryDoctorInspector.instance.store['SELECT 1 AS one'], isNotNull);
    QueryDoctorInspector.instance.store.clear();
  });
}
