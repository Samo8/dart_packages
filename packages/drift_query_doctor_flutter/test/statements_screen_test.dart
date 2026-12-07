import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:drift_query_doctor_flutter/src/ui/statements_screen.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';

import 'support/seed.dart';

const _scan = 'SELECT * FROM recipes WHERE title = ?';
const _sort = 'SELECT * FROM steps ORDER BY body';
const _clean = 'SELECT * FROM photos WHERE id = ?';
const _test = 'SELECT * FROM reviews';

void main() {
  late QueryDoctorInspector inspector;

  // Seeded inside each test, so the store's timers run on its fake clock.
  void seed() {
    final store = InspectorStore(throttle: Duration.zero);
    inspector = QueryDoctorInspector(store: store);
    store
      ..addReport(report(_clean, tables: ['photos']))
      ..addReport(report(_scan, issues: [scan('recipes')]))
      ..addReport(report(_sort, tables: ['steps'], issues: [sort]))
      ..addReport(
        report(
          _test,
          tables: ['reviews'],
          issues: [scan('reviews')],
          callSite: testSite,
        ),
      );
    runs(store, _scan, n: 3, ms: 12);
    runs(store, _clean);
  }

  Future<void> show(WidgetTester tester) async {
    seed();
    tester.view
      ..physicalSize = const Size(1200, 2000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: StatementsScreen(inspector: inspector)),
    );
    // Lets the store's pending change event fire.
    await tester.pump(const Duration(milliseconds: 1));
  }

  testWidgets('lists statements with issues first', (tester) async {
    await show(tester);
    expect(find.text(_scan), findsOneWidget);
    expect(find.text(_sort), findsOneWidget);
    expect(find.text(_test), findsOneWidget);
    expect(find.text(_clean), findsNothing);
    expect(find.text('3× · max 12 ms'), findsOneWidget);
    expect(find.text('test'), findsOneWidget);
  });

  testWidgets('issues only can be turned off', (tester) async {
    await show(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Issues only'));
    await tester.pump();
    expect(find.text(_clean), findsOneWidget);
  });

  testWidgets('filters by kind', (tester) async {
    await show(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'Sort without index'));
    await tester.pump();
    expect(find.text(_sort), findsOneWidget);
    expect(find.text(_scan), findsNothing);
  });

  testWidgets('filters by source', (tester) async {
    await show(tester);
    await tester.tap(find.byKey(const Key('query_doctor_source')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('App code').last);
    await tester.pumpAndSettle();
    expect(find.text(_test), findsNothing);
    expect(find.text(_scan), findsOneWidget);
  });

  testWidgets('filters by table', (tester) async {
    await show(tester);
    await tester.tap(find.byKey(const Key('query_doctor_table')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('steps').last);
    await tester.pumpAndSettle();
    expect(find.text(_sort), findsOneWidget);
    expect(find.text(_scan), findsNothing);
  });

  testWidgets('searches', (tester) async {
    await show(tester);
    await tester.enterText(
      find.byKey(const Key('query_doctor_search')),
      'WHERE title',
    );
    await tester.pump();
    expect(find.text(_scan), findsOneWidget);
    expect(find.text(_sort), findsNothing);
  });

  testWidgets('updates as statements arrive', (tester) async {
    await show(tester);
    inspector.store.addReport(
      report(
        'SELECT * FROM pantry',
        tables: ['pantry'],
        issues: [scan('pantry')],
      ),
    );
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('SELECT * FROM pantry'), findsOneWidget);
  });

  testWidgets('the Runs tab lists runs newest first', (tester) async {
    await show(tester);
    await tester.tap(find.text('Runs'));
    await tester.pumpAndSettle();
    final tiles = tester.widgetList<ListTile>(find.byType(ListTile)).toList();
    expect(tiles, hasLength(4));
    expect((tiles.first.title! as Text).data, _clean);
    expect(find.text('12 ms'), findsNWidgets(3));
  });

  testWidgets('a tap opens the statement', (tester) async {
    await show(tester);
    await tester.tap(find.text(_scan));
    await tester.pumpAndSettle();
    expect(find.text('Statement'), findsOneWidget);
  });

  testWidgets('clear empties the list', (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip('Clear'));
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text(_scan), findsNothing);
    expect(find.textContaining('No statements yet'), findsOneWidget);
  });
}
