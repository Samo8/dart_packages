import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:drift_query_doctor_flutter/src/ui/statement_screen.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';

import 'support/clipboard.dart';
import 'support/seed.dart';

const _sql = 'SELECT * FROM recipes WHERE title = ? ORDER BY minutes';

void main() {
  late QueryDoctorInspector inspector;

  Future<void> show(WidgetTester tester, String sql) async {
    tester.view
      ..physicalSize = const Size(1200, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: StatementScreen(inspector: inspector, sql: sql),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1));
  }

  void seed() {
    inspector = QueryDoctorInspector(
      store: InspectorStore(throttle: Duration.zero),
    );
    inspector.store.addReport(
      report(
        _sql,
        issues: [scan('recipes'), sort],
        plan: const [
          PlanRow(id: 2, parent: 0, detail: 'SCAN recipes'),
          PlanRow(id: 9, parent: 0, detail: 'USE TEMP B-TREE FOR ORDER BY'),
        ],
      ),
    );
    runs(inspector.store, _sql, n: 2, ms: 8);
  }

  testWidgets('shows SQL, plan, call site, issues and timings', (tester) async {
    seed();
    await show(tester, _sql);
    expect(find.text(_sql), findsOneWidget);
    expect(find.text('SCAN recipes'), findsOneWidget);
    expect(find.text('USE TEMP B-TREE FOR ORDER BY'), findsOneWidget);
    expect(find.text(appSite), findsOneWidget);
    expect(find.text('Full scan on recipes'), findsOneWidget);
    // A sort names no table; the statement reads only recipes.
    expect(find.text('Sort without index on recipes'), findsOneWidget);
    expect(find.text('2 runs'), findsOneWidget);
    expect(
      find.text('Typical (median after the first): 8.0 ms'),
      findsOneWidget,
    );
    expect(
      find.text('First run: 8.0 ms (includes plan check)'),
      findsOneWidget,
    );
    expect(
      find.text('Max: 8.0 ms (first run, includes plan check)'),
      findsOneWidget,
    );
  });

  testWidgets('highlights the plan rows with issues', (tester) async {
    seed();
    await show(tester, _sql);
    final row = tester.widget<Text>(find.text('SCAN recipes'));
    expect(row.style!.fontWeight, FontWeight.bold);
  });

  testWidgets('suggests an index and copies it', (tester) async {
    seed();
    final clipboard = ClipboardSpy(tester);
    await show(tester, _sql);
    const index =
        'CREATE INDEX recipes_title_minutes ON recipes (title, minutes);';
    expect(find.text(index), findsOneWidget);
    expect(find.textContaining('Candidate from WHERE'), findsOneWidget);

    await tester.tap(find.byTooltip('Copy recipes_title_minutes'));
    await tester.pump();
    expect(clipboard.text, index);
    expect(find.text('Copied index'), findsOneWidget);
  });

  testWidgets('copies the SQL and the call site', (tester) async {
    seed();
    final clipboard = ClipboardSpy(tester);
    await show(tester, _sql);
    await tester.tap(find.byTooltip('Copy sql'));
    await tester.pump();
    expect(clipboard.text, _sql);
    await tester.tap(find.byTooltip('Copy call site'));
    await tester.pump();
    expect(clipboard.text, appSite);
  });

  testWidgets('a statement without a report says it was not checked', (
    tester,
  ) async {
    seed();
    runs(inspector.store, 'PRAGMA user_version');
    await show(tester, 'PRAGMA user_version');
    expect(find.textContaining('Not checked'), findsOneWidget);
  });

  testWidgets('a cleared statement says so', (tester) async {
    seed();
    await show(tester, _sql);
    inspector.store.clear();
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('This statement was cleared.'), findsOneWidget);
  });

  testWidgets('max after the first run has no plan-check label', (
    tester,
  ) async {
    seed();
    runs(inspector.store, _sql, ms: 20);
    await show(tester, _sql);
    expect(find.text('Max: 20 ms'), findsOneWidget);
  });

  testWidgets('Accept marks the statement known; Unaccept undoes it', (
    tester,
  ) async {
    seed();
    await show(tester, _sql);
    expect(inspector.store.issueCount, 1);

    await tester.tap(find.byTooltip('Accept'));
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('accepted'), findsOneWidget);
    expect(inspector.store.issueCount, 0);
    expect(inspector.report().knownReports.map((r) => r.sql), [_sql]);
    expect(inspector.report().newReports, isEmpty);

    await tester.tap(find.byTooltip('Unaccept'));
    await tester.pump(const Duration(milliseconds: 1));
    expect(find.text('accepted'), findsNothing);
    expect(inspector.store.issueCount, 1);
  });
}
