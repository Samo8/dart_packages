import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/collector.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:test/test.dart';

import 'support/helpers/open_db.dart';
import 'support/test_db.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  TestDb open(QueryDoctorOptions options) =>
      TestDb(NativeDatabase.memory().withQueryDoctor(options));

  group('writes', () {
    test('INSERTs reach onQuery with their table and no plan', () async {
      final seen = <QueryReport>[];
      final db = open(QueryDoctorOptions(onIssue: (_) {}, onQuery: seen.add));
      addTearDown(db.close);
      for (var i = 0; i < 2; i++) {
        await db
            .into(db.items)
            .insert(ItemsCompanion.insert(category: 'a', title: 't$i'));
      }
      final insert = seen.where((r) => r.sql.startsWith('INSERT')).single;
      expect(insert.tables, ['items']);
      expect(insert.plan, isEmpty);
      expect(insert.issues, isEmpty);
      expect(insert.isWrite, isTrue);
      expect(insert.isChecked, isFalse);
      expect(insert.callSite, contains('writes_and_call_sites_test.dart'));
    });

    test('INSERTs are not recorded without onQuery', () async {
      final issues = <QueryReport>[];
      final db = open(QueryDoctorOptions(onIssue: issues.add));
      addTearDown(db.close);
      await db
          .into(db.items)
          .insert(ItemsCompanion.insert(category: 'a', title: 't'));
      expect(issues, isEmpty);
    });

    test('insertTable reads quoted names and OR clauses', () {
      expect(
        QueryDoctor.insertTable('INSERT INTO "items" ("a") VALUES (?)'),
        'items',
      );
      expect(
        QueryDoctor.insertTable('INSERT OR REPLACE INTO tags VALUES (1)'),
        'tags',
      );
      expect(QueryDoctor.insertTable('REPLACE INTO "a""b" VALUES (1)'), 'a"b');
      expect(QueryDoctor.insertTable('SELECT 1'), isNull);
    });

    test('tables with only writes and tables not checked', () {
      final report = QueryDoctorReport(
        schema: SchemaMap([
          for (final t in ['items', 'tags', 'statuses'])
            SchemaTable(
              name: t,
              columns: const [],
              indexes: const [],
              foreignKeys: const [],
            ),
        ]),
        reports: const [
          QueryReport(
            sql: 'SELECT * FROM items WHERE id = ?',
            plan: [PlanRow(id: 2, parent: 0, detail: 'SEARCH items')],
            issues: [],
            tables: ['items'],
          ),
          QueryReport(
            sql: 'INSERT INTO tags VALUES (?)',
            plan: [],
            issues: [],
            tables: ['tags'],
          ),
        ],
      );
      expect(report.tablesNotChecked, ['tags', 'statuses']);
      expect(report.tablesOnlyWritten, ['tags']);
      expect(report.summary['tablesNotChecked'], ['tags', 'statuses']);
      expect(
        report.toMarkdown(),
        contains(
          'Not checked (no statement read them): `statuses`. '
          'Only writes seen: `tags`.',
        ),
      );
    });
  });

  group('call sites', () {
    test("the collector's own schema lookups are never recorded", () async {
      final dir = Directory.systemTemp.createTempSync('query_doctor_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final collector = QueryReportCollector(dir.path, recordAll: true);
      final db = open(
        QueryDoctorOptions(onIssue: (_) {}, onQuery: collector.add),
      );
      addTearDown(db.close);
      await collector.addSchema(db);
      await (db.select(db.items)..where((t) => t.id.equals(1))).get();

      final sql = QueryReportCollector.readReports(dir.path).map((r) => r.sql);
      expect(sql, hasLength(1));
      expect(sql.single, startsWith('SELECT * FROM "items"'));
    });

    test('skipFrames passes over a helper that only runs the query', () async {
      Future<String?> callSite(List<String> skip) async {
        final seen = <QueryReport>[];
        final db = open(
          QueryDoctorOptions(onIssue: seen.add, skipFrames: skip),
        );
        await countItems(db);
        await db.close();
        return seen.single.callSite;
      }

      expect(await callSite(const []), contains('helpers/open_db.dart'));
      final skipped = await callSite(const ['test/support/helpers/']);
      expect(skipped, contains('writes_and_call_sites_test.dart'));
    });
  });
}
