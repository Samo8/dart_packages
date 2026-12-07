import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/recipe_db.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('empty before a database is attached', () async {
    final inspector = QueryDoctorInspector();
    expect(inspector.isAttached, isFalse);
    expect((await inspector.readSchema()).tables, isEmpty);
  });

  group('attached', () {
    late QueryDoctorInspector inspector;
    late RecipeDb db;

    setUp(() async {
      inspector = QueryDoctorInspector(
        store: InspectorStore(throttle: Duration.zero),
      );
      db = RecipeDb(
        NativeDatabase.memory().withQueryDoctorInspector(
          QueryDoctorOptions(onIssue: (_) {}),
          inspector,
        ),
      );
      await db.recipesNamed('Flatbread'); // opens the database
    });

    tearDown(() => db.close());

    test('reads the same schema as SchemaMap.read', () async {
      final schema = await inspector.readSchema();
      expect(schema.tables.map((t) => t.name), ['recipes', 'steps']);
      final steps = schema.tables.last;
      expect(steps.indexes.single.columns, ['recipe_id']);
      expect(steps.foreignKeys.single.table, 'recipes');

      final direct = await QueryDoctor.unchecked(() => SchemaMap.read(db));
      expect(schema.toJson(), direct.toJson());
    });

    test('records and checks none of its own statements', () async {
      final statements = inspector.store.statements.length;
      final runs = inspector.store.runs.length;
      await inspector.readSchema();
      expect(inspector.store.statements, hasLength(statements));
      expect(inspector.store.runs, hasLength(runs));
    });
  });
}
