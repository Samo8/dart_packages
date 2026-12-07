import 'dart:convert';

import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:drift_query_doctor_flutter/src/ui/statement_screen.dart';
import 'package:drift_query_doctor_flutter/src/ui/statements_screen.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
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
      MaterialApp(home: StatementsScreen(inspector: inspector)),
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
    expect(md, contains('2 runs, average 5.0 ms'));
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
}
