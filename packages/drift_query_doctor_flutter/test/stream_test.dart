import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:drift_query_doctor_flutter/src/ui/statement_screen.dart';
import 'package:flutter/material.dart' // ignore: deprecated_member_use
    hide Baseline;
import 'package:flutter_test/flutter_test.dart';

import 'support/recipe_db.dart';

const _sql = 'SELECT * FROM recipes WHERE title = ?';

/// The line of this file that holds [marker], as a call site shows it.
String _line(String marker) {
  final lines = File('test/stream_test.dart').readAsLinesSync();
  return 'stream_test.dart ${lines.indexWhere((l) => l.contains(marker)) + 1}:';
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late QueryDoctorInspector inspector;
  late RecipeDb db;

  setUp(() {
    inspector = QueryDoctorInspector(
      store: InspectorStore(throttle: Duration.zero),
    );
    db = RecipeDb(
      NativeDatabase.memory().withQueryDoctorInspector(
        QueryDoctorOptions(onIssue: (_) {}),
        inspector,
      ),
    );
  });

  tearDown(() => db.close());

  Stream<List<QueryRow>> watchTitled() => db.watchRecipesNamed('Lentil soup');

  /// Listens, then inserts a recipe so drift runs the query again.
  Future<void> listenAndInsert(Stream<List<QueryRow>> stream) async {
    final sub = stream.listen((_) {});
    await pumpEventQueue();
    await db.addRecipeAndNotify('Lentil soup', 40);
    await pumpEventQueue();
    await sub.cancel();
  }

  test('a watch() query is a stream query with its re-runs counted', () async {
    await listenAndInsert(watchTitled());
    final entry = inspector.store[_sql]!;
    expect(entry.isStream, isTrue);
    expect(entry.report!.isStream, isTrue);
    expect(entry.runs, 2);
    expect(entry.streamRuns, 2);
    expect(entry.reruns, 1);
    // Either the line that called watch() or the stream label: never empty.
    expect(entry.report!.callSiteLabel, isNotNull);
    expect(inspector.store.runs.first.fromStream, isTrue);
  });

  test('traced() names the line that called watch()', () async {
    await listenAndInsert(watchTitled().traced()); // watch() is called here
    final report = inspector.store[_sql]!.report!;
    expect(report.isStream, isTrue);
    expect(report.callSite, contains(_line('// watch() is called here')));
  });

  test('a get() is not a stream run', () async {
    await db.recipesNamed('Flatbread');
    expect(inspector.store[_sql]!.isStream, isFalse);
    expect(inspector.store.runs.first.fromStream, isFalse);
  });

  group('without a call site', () {
    late InspectorStore store;

    setUp(() {
      store = InspectorStore(throttle: Duration.zero);
      inspector = QueryDoctorInspector(store: store);
      store.addReport(
        const QueryReport(
          sql: _sql,
          plan: [PlanRow(id: 2, parent: 0, detail: 'SCAN recipes')],
          issues: [
            QueryIssue(
              kind: IssueKind.fullScan,
              table: 'recipes',
              detail: 'SCAN recipes',
            ),
          ],
          tables: ['recipes'],
          isStream: true,
        ),
      );
      for (var i = 0; i < 3; i++) {
        store.addRun(
          QueryRun(
            sql: _sql,
            kind: RunKind.select,
            startedAt: DateTime.utc(2026, 1, 1, 12, 0, i),
            duration: const Duration(milliseconds: 2),
            fromStream: true,
          ),
        );
      }
    });

    testWidgets('the list labels the row and shows a stream chip', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(home: QueryDoctorScreen(inspector: inspector)),
      );
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.text(QueryReport.streamLabel), findsOneWidget);
      expect(find.text(_sql), findsOneWidget);
      expect(find.text('stream'), findsOneWidget);
      expect(find.text('3× (2 re-runs) · typ 2.0 ms'), findsOneWidget);
    });

    testWidgets('the detail says so and points to traced()', (tester) async {
      tester.view
        ..physicalSize = const Size(1200, 2400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: StatementScreen(inspector: inspector, sql: _sql),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.textContaining('Add .traced()'), findsOneWidget);
      expect(
        find.text('Re-runs after table changes: 2 (first fetch not counted)'),
        findsOneWidget,
      );
    });

    test('Markdown says it is a stream query', () {
      final md = statementMarkdown(store[_sql]!);
      expect(md, contains('${QueryReport.streamLabel}.'));
      expect(md, contains('3 runs (2 re-runs after table changes)'));
    });
  });
}
