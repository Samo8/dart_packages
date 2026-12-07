import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:drift_query_doctor_flutter/src/errors.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/recipe_db.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('describeError', () {
    final constraint = SqliteException(
      extendedResultCode: 2067,
      message: 'UNIQUE constraint failed: pantry.item',
      operation: 'executing statement',
      causingStatement: 'INSERT INTO pantry (item) VALUES (?)',
      parametersToStatement: ['secret flour'],
    );

    test('keeps type, code and the first line, never parameters', () {
      final text = describeError(constraint);
      expect(
        text,
        'SqliteException(2067): UNIQUE constraint failed: pantry.item',
      );
      expect(constraint.toString(), contains('secret flour'));
      expect(text, isNot(contains('secret flour')));
    });

    test('replaces quoted text', () {
      final e = SqliteException(
        extendedResultCode: 275,
        message: "CHECK constraint failed: note <> 'grandma''s recipe'",
      );
      expect(
        describeError(e),
        "SqliteException(275): CHECK constraint failed: note <> '…'",
      );
      expect(
        describeError(StateError('Bad value "pancakes" and `butter`')),
        "StateError: Bad state: Bad value '…' and '…'",
      );
    });

    test('other errors: type and first line only', () {
      expect(
        describeError(Exception('first line\nsecond line with a value')),
        'Exception: first line',
      );
      expect(describeError(ArgumentError('x' * 300)).length, lessThan(240));
    });
  });

  test('a failed run stores no argument values', () async {
    final inspector = QueryDoctorInspector(
      store: InspectorStore(throttle: Duration.zero),
    );
    final db = RecipeDb(
      NativeDatabase.memory().withQueryDoctorInspector(
        QueryDoctorOptions(onIssue: (_) {}),
        inspector,
      ),
    );
    addTearDown(db.close);
    const insert = 'INSERT INTO recipes (id, title, minutes) VALUES (?, ?, ?)';
    final args = [
      Variable.withInt(1),
      Variable.withString('Secret family stew'),
      Variable.withInt(90),
    ];
    await db.customInsert(insert, variables: args);
    await expectLater(
      db.customInsert(insert, variables: args),
      throwsA(isA<Object>()),
    );
    final error = inspector.store.runs.first.error!;
    expect(
      error,
      startsWith('SqliteException(1555): UNIQUE constraint failed'),
    );
    expect(error, isNot(contains('Secret family stew')));
    expect(error, isNot(contains('\n')));
  });
}
