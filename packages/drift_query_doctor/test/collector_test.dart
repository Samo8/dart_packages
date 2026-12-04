import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/collector.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:test/test.dart';

import 'support/test_db.dart';

QueryReport _report(String sql, {String? callSite}) => QueryReport(
  sql: sql,
  callSite: callSite,
  plan: const [PlanRow(id: 2, parent: 0, detail: 'SCAN items')],
  issues: const [
    QueryIssue(kind: IssueKind.fullScan, table: 'items', detail: 'SCAN items'),
  ],
);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('query_doctor_'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('QueryReport and SchemaMap round-trip through JSON', () async {
    final r = _report('SELECT * FROM items WHERE title = ?', callSite: 'x 1:2');
    final back = QueryReport.fromJson(
      jsonDecode(jsonEncode(r.toJson())) as Map<String, Object?>,
    );
    expect(back.toJson(), r.toJson());

    final db = TestDb(NativeDatabase.memory());
    addTearDown(db.close);
    final schema = await SchemaMap.read(db);
    final schemaBack = SchemaMap.fromJson(
      jsonDecode(jsonEncode(schema.toJson())) as Map<String, Object?>,
    );
    expect(schemaBack.toJson(), schema.toJson());
  });

  test(
    'isolates write their own files; merged by SQL, no broken lines',
    () async {
      final path = dir.path;
      // Several isolates at once, as test files run, all writing the shared
      // statement and some of their own.
      await Future.wait([
        for (var n = 0; n < 4; n++)
          Isolate.run(() {
            final c = QueryReportCollector(path);
            for (var i = 0; i < 200; i++) {
              c.add(_report('SELECT * FROM items WHERE title = ?'));
              c.add(_report('SELECT * FROM items WHERE n = $n AND i = $i'));
            }
          }),
      ]);

      final files = dir.listSync().whereType<File>().toList();
      expect(files, hasLength(4));
      for (final f in files) {
        for (final line in f.readAsLinesSync()) {
          expect(() => jsonDecode(line), returnsNormally);
        }
      }
      final reports = QueryReportCollector.readReports(path);
      expect(reports, hasLength(1 + 4 * 200));
      expect(
        reports.map((r) => r.sql).toList(),
        orderedEquals([...reports.map((r) => r.sql)]..sort()),
      );
    },
  );

  test('recordAll keeps clean statements; without it they are dropped', () {
    const clean = QueryReport(
      sql: 'SELECT * FROM items WHERE id = ?',
      plan: [],
      issues: [],
      tables: ['items'],
      callSite: 'main (package:app/dao.dart 3:4)',
    );
    QueryReportCollector('${dir.path}/issues').add(clean);
    expect(QueryReportCollector.readReports('${dir.path}/issues'), isEmpty);

    QueryReportCollector('${dir.path}/all', recordAll: true).add(clean);
    final back = QueryReportCollector.readReports('${dir.path}/all').single;
    expect(back.tables, ['items']);
    expect(back.callSiteFile, 'package:app/dao.dart');
  });

  test('works as onIssue, with the schema saved for the report', () async {
    final collector = QueryReportCollector(dir.path);
    final db = TestDb(
      NativeDatabase.memory().withQueryDoctor(
        QueryDoctorOptions(onIssue: collector.add),
      ),
    );
    addTearDown(db.close);
    await (db.select(db.items)..where((t) => t.title.equals('x'))).get();
    await collector.addSchema(db);

    expect(QueryReportCollector.readReports(dir.path), hasLength(1));
    expect(
      QueryReportCollector.readSchema(dir.path).tables.map((t) => t.name),
      ['items', 'statuses', 'tags'],
    );
  });
}
