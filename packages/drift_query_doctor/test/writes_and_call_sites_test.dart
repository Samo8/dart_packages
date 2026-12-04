import 'dart:async';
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
      // An INSERT is not explained, so it is not a clean statement.
      expect(report.summary['cleanStatements'], 1);
      expect(report.summary['insertStatements'], 1);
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

    test(
      'app code running a statement a test ran first is reported too',
      () async {
        final seen = <QueryReport>[];
        // Frames of this file are skipped, so a query made here has no call
        // site: not test code. The helper stays test code.
        final db = open(
          QueryDoctorOptions(
            onIssue: seen.add,
            skipFrames: const ['writes_and_call_sites_test.dart'],
          ),
        );
        addTearDown(db.close);
        await countItems(db);
        await countItems(db);
        expect(seen.map((r) => r.isTestCallSite), [true]);
        await db
            .customSelect(
              'SELECT count(*) FROM items WHERE title = ?',
              variables: [const Variable('y')],
            )
            .get();
        expect(seen.map((r) => r.isTestCallSite), [true, false]);
        await countItems(db);
        expect(seen, hasLength(2));
      },
    );
  });

  group('interceptor', () {
    test('batches are checked, and their INSERTs recorded', () async {
      final issues = <QueryReport>[];
      final all = <QueryReport>[];
      final db = open(
        QueryDoctorOptions(onIssue: issues.add, onQuery: all.add),
      );
      addTearDown(db.close);
      await db.batch((b) {
        b.insert(db.items, ItemsCompanion.insert(category: 'a', title: 't'));
        b.insert(db.items, ItemsCompanion.insert(category: 'b', title: 'u'));
        b.deleteWhere(db.items, (t) => t.title.equals('t'));
      });
      final delete = issues.single;
      expect(await db.select(db.items).get(), hasLength(1));
      expect(delete.sql, startsWith('DELETE FROM "items"'));
      expect(delete.issues.single.kind, IssueKind.fullScan);
      expect(all.where((r) => r.sql.startsWith('INSERT')), hasLength(1));
    });

    test('a throwing callback does not stop the query', () async {
      final errors = <Object>[];
      final rows = await runZonedGuarded(() async {
        final db = open(
          QueryDoctorOptions(onIssue: (_) => throw StateError('callback')),
        );
        addTearDown(db.close);
        return (db.select(db.items)..where((t) => t.title.equals('x'))).get();
      }, (e, _) => errors.add(e));
      expect(rows, isEmpty);
      expect(errors.single, isA<StateError>());
    });
  });
}
