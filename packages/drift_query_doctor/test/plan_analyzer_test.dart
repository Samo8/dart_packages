import 'dart:convert';
import 'dart:io';

import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:test/test.dart';

/// Plans recorded from real sqlite by `tool/record_plans.dart`.
final _plans = {
  for (final c
      in jsonDecode(File('test/fixtures/plans.json').readAsStringSync())
          as List)
    c['name'] as String: (
      sql: c['sql'] as String,
      rows: [
        for (final r in c['rows'] as List)
          PlanRow.fromMap((r as Map).cast<String, Object?>()),
      ],
    ),
};

void main() {
  const analyzer = PlanAnalyzer();

  List<QueryIssue> analyze(String name, {PlanAnalyzer a = analyzer}) {
    final plan = _plans[name] ?? (throw StateError('No recorded plan $name'));
    return a.analyze(plan.rows, sql: plan.sql);
  }

  QueryIssue scan(String table, String detail) =>
      QueryIssue(kind: IssueKind.fullScan, table: table, detail: detail);
  QueryIssue tempBTree(String detail) =>
      QueryIssue(kind: IssueKind.tempBTree, table: null, detail: detail);

  group('recorded plans', () {
    test('no issues for searches using an index or primary key', () {
      for (final name in [
        'by_rowid',
        'by_indexed_column',
        'order_by_indexed',
        'covering_index',
        'without_rowid_lookup',
        'constant_row',
        'cte',
      ]) {
        expect(analyze(name), isEmpty, reason: name);
      }
    });

    test('full scan with or without a WHERE clause', () {
      expect(analyze('select_all'), [scan('a', 'SCAN a')]);
      expect(analyze('by_unindexed_column'), [scan('a', 'SCAN a')]);
    });

    test('ORDER BY, GROUP BY and DISTINCT without an index', () {
      expect(analyze('order_by_unindexed'), [
        scan('a', 'SCAN a'),
        tempBTree('USE TEMP B-TREE FOR ORDER BY'),
      ]);
      expect(analyze('group_by_unindexed'), [
        scan('a', 'SCAN a'),
        tempBTree('USE TEMP B-TREE FOR GROUP BY'),
      ]);
      expect(analyze('distinct_unindexed'), [
        scan('a', 'SCAN a'),
        tempBTree('USE TEMP B-TREE FOR DISTINCT'),
      ]);
    });

    test('join scans the unindexed side', () {
      expect(analyze('join_unindexed'), [scan('b', 'SCAN b')]);
    });

    test('automatic index', () {
      expect(analyze('join_automatic_index'), [
        scan('a', 'SCAN a'),
        const QueryIssue(
          kind: IssueKind.automaticIndex,
          table: 'b',
          detail: 'SEARCH b USING AUTOMATIC COVERING INDEX (label=?)',
        ),
      ]);
    });

    test('aliases map back to real tables', () {
      expect(analyze('drift_alias'), [scan('b', 'SCAN t1')]);
      expect(analyze('plain_alias'), [scan('a', 'SCAN x')]);
    });

    test('subqueries: real tables reported, derived tables skipped', () {
      expect(analyze('in_subquery'), [
        scan('a', 'SCAN a'),
        scan('b', 'SCAN b'),
      ]);
      expect(analyze('from_subquery'), [
        scan('a', 'SCAN a'),
        tempBTree('USE TEMP B-TREE FOR GROUP BY'),
      ]);
    });

    test('UPDATE and DELETE with an unindexed WHERE', () {
      expect(analyze('update_unindexed'), [scan('a', 'SCAN a')]);
      expect(analyze('delete_unindexed'), [scan('b', 'SCAN b')]);
    });

    test('allowTables drops issues for that table, after alias resolution', () {
      const allowB = PlanAnalyzer(allowTables: {'b'});
      expect(analyze('drift_alias', a: allowB), isEmpty);
      expect(analyze('join_automatic_index', a: allowB), [scan('a', 'SCAN a')]);
    });

    test('sqlite internal tables and pragmas are ignored', () {
      expect(analyze('sqlite_master'), isEmpty);
      expect(analyze('doctor_table_lookup'), isEmpty);
      expect(analyze('pragma_sorted'), isEmpty);
    });

    test('tablesRead lists real tables, aliases resolved', () {
      Set<String> read(String name) {
        final plan = _plans[name]!;
        return analyzer.tablesRead(plan.rows, sql: plan.sql);
      }

      expect(read('drift_alias'), {'a', 'b'});
      expect(read('by_indexed_column'), {'a'});
      expect(read('in_subquery'), {'a', 'b'});
      expect(read('from_subquery'), {'a'});
      expect(read('doctor_table_lookup'), isEmpty);
      expect(read('constant_row'), isEmpty);
    });

    test('knownTables limits scans to real tables', () {
      const known = PlanAnalyzer(knownTables: {'a'});
      expect(analyze('in_subquery', a: known), [scan('a', 'SCAN a')]);
    });
  });

  group('hand-written rows', () {
    List<QueryIssue> run(List<String> details, {String? sql}) =>
        analyzer.analyze([
          for (final (i, d) in details.indexed)
            PlanRow(id: i + 1, parent: 0, detail: d),
        ], sql: sql);

    test('quoted names are unquoted', () {
      expect(run(['SCAN "my table"']), [scan('my table', 'SCAN "my table"')]);
    });

    test('alias after JOIN keyword is not lost', () {
      expect(run(['SCAN y'], sql: 'SELECT * FROM a JOIN b y ON y.id = a.id'), [
        scan('b', 'SCAN y'),
      ]);
    });

    test('without sql, the alias is reported as is', () {
      expect(run(['SCAN t0']), [scan('t0', 'SCAN t0')]);
    });

    test('subquery placeholders and unknown rows are ignored', () {
      expect(
        run(['SCAN (subquery-1)', 'MULTI-INDEX OR', 'SCAN CONSTANT ROW']),
        isEmpty,
      );
    });

    test('PlanRow.fromMap ignores notused', () {
      final row = PlanRow.fromMap({
        'id': 2,
        'parent': 0,
        'notused': 216,
        'detail': 'SCAN a',
      });
      expect((row.id, row.parent, row.detail), (2, 0, 'SCAN a'));
    });
  });
}
