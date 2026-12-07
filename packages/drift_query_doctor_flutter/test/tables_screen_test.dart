import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/src/ui/query_doctor_screen.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';

import 'support/seed.dart';

const _scan = 'SELECT * FROM recipes WHERE title = ?';
const _steps = 'SELECT * FROM steps WHERE recipe_id = ?';
const _insert = 'INSERT INTO pantry (item) VALUES (?)';

void main() {
  late FakeInspector inspector;

  Future<void> showTables(WidgetTester tester) async {
    inspector = FakeInspector(recipeSchema);
    inspector.store
      ..addReport(report(_scan, issues: [scan('recipes')]))
      ..addReport(report(_steps, tables: ['steps']))
      ..addReport(report(_insert, tables: ['pantry'], plan: const []));
    runs(inspector.store, _scan, n: 2);
    tester.view
      ..physicalSize = const Size(1200, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: QueryDoctorScreen(inspector: inspector)),
    );
    await tester.tap(find.text('Tables'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists tables, those with issues first', (tester) async {
    await showTables(tester);
    final titles = [
      for (final t in tester.widgetList<ListTile>(find.byType(ListTile)))
        if (t.title case Text(:final data?)) data,
    ];
    expect(titles, containsAllInOrder(['recipes', 'pantry', 'steps']));
    expect(find.text('1 statement with issues'), findsOneWidget);
    expect(find.text('only written'), findsOneWidget);
  });

  testWidgets('a table shows columns, indexes, references, statements '
      'and suggestions', (tester) async {
    await showTables(tester);
    await tester.tap(find.text('recipes'));
    await tester.pumpAndSettle();

    expect(find.text('title'), findsOneWidget);
    expect(find.text('PK'), findsOneWidget);
    expect(find.text('boolean'), findsOneWidget);
    expect(find.text('steps.recipe_id'), findsOneWidget); // referenced by
    expect(find.text(_scan), findsOneWidget);
    expect(
      find.text('CREATE INDEX recipes_title ON recipes (title);'),
      findsOneWidget,
    );
  });

  testWidgets('a table shows its foreign keys and indexes', (tester) async {
    await showTables(tester);
    await tester.tap(find.text('steps'));
    await tester.pumpAndSettle();
    expect(find.text('→ recipes'), findsOneWidget);
    expect(find.text('steps_recipe_id (recipe_id)'), findsOneWidget);
  });

  testWidgets('a statement opens from its table', (tester) async {
    await showTables(tester);
    await tester.tap(find.text('recipes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(_scan));
    await tester.pumpAndSettle();
    expect(find.text('Statement'), findsOneWidget);
  });

  testWidgets('without a schema, lists the tables statements named', (
    tester,
  ) async {
    inspector = FakeInspector(const SchemaMap([]));
    inspector.store.addReport(report(_scan, issues: [scan('recipes')]));
    await tester.pumpWidget(
      MaterialApp(home: QueryDoctorScreen(inspector: inspector)),
    );
    await tester.tap(find.text('Tables'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No schema yet'), findsOneWidget);
    expect(find.text('recipes'), findsOneWidget);
  });
}
