// Run: dart run example/drift_query_doctor_example.dart
//
// Opens an in-memory database with the doctor attached, runs a few queries
// and prints the issues, then a Markdown report with the schema diagram.
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';

/// A database without generated code, to keep the example short. With
/// generated code, attach the doctor the same way: `MyDb(executor)`.
class AppDb extends GeneratedDatabase {
  AppDb(super.executor);

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await customStatement(
        'CREATE TABLE recipes (id INTEGER PRIMARY KEY, cuisine TEXT, '
        'created_at INTEGER)',
      );
      await customStatement(
        'CREATE INDEX recipes_cuisine ON recipes (cuisine)',
      );
      await customStatement(
        'CREATE TABLE reviews (id INTEGER PRIMARY KEY, '
        'recipe_id INTEGER REFERENCES recipes (id), body TEXT)',
      );
    },
  );
}

Future<void> main() async {
  final doctor = QueryDoctor();
  // In an app: AppDb(NativeDatabase.createInBackground(file).withQueryDoctor())
  final db = AppDb(NativeDatabase.memory().interceptWith(doctor));

  // Uses recipes_cuisine: no issue.
  await db
      .customSelect(
        'SELECT * FROM recipes WHERE cuisine = ?',
        variables: [Variable.withString('open')],
      )
      .get();

  // Full scan plus a temp B-tree: created_at has no index.
  await db.customSelect('SELECT * FROM recipes ORDER BY created_at DESC').get();

  // reviews.recipe_id has no index, so the join scans reviews.
  await db
      .customSelect(
        'SELECT r.id, v.body FROM recipes r JOIN reviews v ON v.recipe_id = r.id '
        'WHERE r.cuisine = ?',
        variables: [Variable.withString('open')],
      )
      .get();

  final report = QueryDoctorReport(
    schema: await SchemaMap.read(db),
    reports: doctor.reports,
  );
  print('\n${report.toMarkdown()}');
  await db.close();
}
