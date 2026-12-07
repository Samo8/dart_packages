import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:drift_query_doctor_flutter/src/ui/filter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/seed.dart';

void main() {
  late InspectorStore store;

  setUp(() {
    store = InspectorStore(throttle: Duration.zero)
      ..addReport(
        report(
          'SELECT * FROM recipes WHERE title = ?',
          issues: [scan('recipes')],
        ),
      )
      ..addReport(
        report(
          'SELECT * FROM steps ORDER BY body',
          tables: ['steps'],
          issues: [sort],
        ),
      )
      ..addReport(
        report(
          'SELECT * FROM reviews',
          tables: ['reviews'],
          issues: [scan('reviews')],
          callSite: testSite,
        ),
      )
      ..addReport(
        report('SELECT * FROM photos WHERE id = ?', tables: ['photos']),
      )
      ..addRun(
        QueryRun(
          sql: 'PRAGMA user_version',
          kind: RunKind.select,
          startedAt: t0,
          duration: Duration.zero,
        ),
      );
  });

  List<String> sqls(StatementFilter f) => [
    for (final e in f.apply(store.statements)) e.sql,
  ];

  test('by default, every statement with issues', () {
    expect(sqls(const StatementFilter()), hasLength(3));
  });

  test('issuesOnly off shows clean and unchecked statements too', () {
    expect(sqls(const StatementFilter(issuesOnly: false)), hasLength(5));
  });

  test('by kind', () {
    expect(sqls(const StatementFilter(kinds: {IssueKind.tempBTree})), [
      'SELECT * FROM steps ORDER BY body',
    ]);
  });

  test('by table, counting a sort on the only table read', () {
    expect(sqls(const StatementFilter(table: 'steps')), [
      'SELECT * FROM steps ORDER BY body',
    ]);
    expect(sqls(const StatementFilter(table: 'photos', issuesOnly: false)), [
      'SELECT * FROM photos WHERE id = ?',
    ]);
  });

  test('by source', () {
    expect(sqls(const StatementFilter(source: SourceFilter.test)), [
      'SELECT * FROM reviews',
    ]);
    expect(
      sqls(const StatementFilter(source: SourceFilter.app)),
      isNot(contains('SELECT * FROM reviews')),
    );
  });

  test('search matches SQL, tables and call site, ignoring case', () {
    expect(sqls(const StatementFilter(search: 'ORDER by')), [
      'SELECT * FROM steps ORDER BY body',
    ]);
    expect(sqls(const StatementFilter(search: 'REVIEWS')), [
      'SELECT * FROM reviews',
    ]);
    expect(sqls(const StatementFilter(search: 'recipes_dao_test')), [
      'SELECT * FROM reviews',
    ]);
  });

  test('copyWith can drop the table', () {
    const f = StatementFilter(table: 'steps');
    expect(f.copyWith(clearTable: true).table, isNull);
    expect(f.copyWith(search: 'x').table, 'steps');
  });
}
