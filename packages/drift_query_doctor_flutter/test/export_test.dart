import 'dart:convert';

import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:drift_query_doctor_flutter/src/ui/statement_screen.dart';
import 'package:flutter/material.dart' // ignore: deprecated_member_use
    hide Baseline;
import 'package:flutter_test/flutter_test.dart';

import 'support/clipboard.dart';
import 'support/seed.dart';

const _scan = 'SELECT * FROM recipes WHERE title = ?';

void main() {
  late FakeInspector inspector;

  void seed() {
    inspector = FakeInspector(recipeSchema);
    inspector.store
      ..addReport(report(_scan, issues: [scan('recipes')]))
      ..addReport(
        report('SELECT * FROM steps WHERE recipe_id = ?', tables: ['steps']),
      );
    runs(inspector.store, _scan, n: 2, ms: 5);
  }

  Future<void> exportVia(WidgetTester tester, ExportFormat format) async {
    await tester.pumpWidget(
      MaterialApp(home: QueryDoctorScreen(inspector: inspector)),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.tap(find.byTooltip('Export'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(format.label));
    await tester.pumpAndSettle();
  }

  for (final format in ExportFormat.values) {
    testWidgets('copies the ${format.name} report', (tester) async {
      seed();
      final clipboard = ClipboardSpy(tester);
      await exportVia(tester, format);
      final expected = await tester.runAsync(
        () => exportReport(inspector, format),
      );
      expect(clipboard.text, expected);
      expect(find.text('Copied ${format.label}'), findsOneWidget);
    });
  }

  test('the reports hold the recorded statements and the schema', () async {
    seed();
    final md = await exportReport(inspector, ExportFormat.markdown);
    final report = inspector.report(schema: recipeSchema);
    expect(md, report.toMarkdown());
    expect(md, contains('CREATE INDEX recipes_title ON recipes (title);'));
    expect(md, contains('erDiagram'));

    final json =
        jsonDecode(await exportReport(inspector, ExportFormat.json))
            as Map<String, Object?>;
    expect(json, jsonDecode(jsonEncode(report.toJson())));
    expect(json['version'], 1);

    final html = await exportReport(inspector, ExportFormat.html);
    expect(html, startsWith('<!DOCTYPE html>'));
  });

  testWidgets('with onShare, hands over the file name and text', (
    tester,
  ) async {
    seed();
    final shared = <(String, String)>[];
    inspector.onShare = (name, text) => shared.add((name, text));
    final clipboard = ClipboardSpy(tester);
    await exportVia(tester, ExportFormat.markdown);
    expect(shared.single.$1, 'query_doctor.md');
    expect(shared.single.$2, contains('# Query doctor report'));
    expect(clipboard.text, isNull);
  });

  testWidgets('shares one statement as Markdown', (tester) async {
    seed();
    final clipboard = ClipboardSpy(tester);
    tester.view
      ..physicalSize = const Size(1200, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: StatementScreen(inspector: inspector, sql: _scan),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1));
    await tester.tap(find.byTooltip('Share as Markdown'));
    await tester.pump();
    final md = clipboard.text!;
    expect(md, startsWith('## Full scan'));
    expect(md, contains('At `$appSite`'));
    expect(md, contains('```sql\n$_scan\n```'));
    expect(md, contains('SCAN recipes'));
    expect(md, contains('CREATE INDEX recipes_title ON recipes (title);'));
    expect(
      md,
      contains('2 runs, typical 5.0 ms, first 5.0 ms (includes plan check)'),
    );
  });

  test('statementMarkdown marks test code and unchecked statements', () {
    final store = InspectorStore(throttle: Duration.zero)
      ..addReport(report(_scan, issues: [scan('recipes')], callSite: testSite));
    runs(store, 'PRAGMA user_version');
    expect(statementMarkdown(store[_scan]!), contains('(test code)'));
    expect(
      statementMarkdown(store['PRAGMA user_version']!),
      startsWith('## Not checked'),
    );
  });

  test('the baseline export is what the CLI reads, and loads back', () async {
    seed();
    inspector.store.accept(_scan);
    final text = await exportReport(inspector, ExportFormat.baseline);
    final baseline = Baseline.fromJson(
      jsonDecode(text) as Map<String, Object?>,
    );
    expect(baseline.entries.single.sql, _scan);
    expect(baseline.entries.single.kind, IssueKind.fullScan);

    final other = FakeInspector(recipeSchema)..loadBaseline(text);
    other.store.addReport(report(_scan, issues: [scan('recipes')]));
    expect(other.store.isAccepted(other.store[_scan]!), isTrue);
    expect(() => other.loadBaseline('[]'), throwsFormatException);
  });

  testWidgets('onShare with an origin gets the button rectangle', (
    tester,
  ) async {
    seed();
    Rect? shared;
    void share(String name, String text, {Rect? origin}) => shared = origin;
    inspector.onShare = share;
    await exportVia(tester, ExportFormat.json);
    expect(shared, isNotNull);
    final button = tester.getRect(find.byTooltip('Export'));
    expect(shared!.center, button.center);
  });
}
