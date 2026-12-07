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
    for (final e in f.apply(store.statements, store.isAccepted)) e.sql,
  ];

  test('by default, app statements with issues', () {
    expect(sqls(const StatementFilter()), hasLength(2));
    expect(sqls(const StatementFilter(source: SourceFilter.all)), hasLength(3));
  });

  test('issuesOnly off shows clean and unchecked statements too', () {
    expect(
      sqls(const StatementFilter(issuesOnly: false, source: SourceFilter.all)),
      hasLength(5),
    );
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
    const all = SourceFilter.all;
    expect(sqls(const StatementFilter(search: 'REVIEWS', source: all)), [
      'SELECT * FROM reviews',
    ]);
    expect(
      sqls(const StatementFilter(search: 'recipes_dao_test', source: all)),
      ['SELECT * FROM reviews'],
    );
  });

  test('copyWith can drop the table', () {
    const f = StatementFilter(table: 'steps');
    expect(f.copyWith(clearTable: true).table, isNull);
    expect(f.copyWith(search: 'x').table, 'steps');
  });

  test('accepted statements leave "Issues only" but not the full list', () {
    const sql = 'SELECT * FROM recipes WHERE title = ?';
    store.accept(sql);
    expect(sqls(const StatementFilter()), [
      'SELECT * FROM steps ORDER BY body',
    ]);
    expect(
      const StatementFilter().accepts(store[sql]!, store.isAccepted),
      isFalse,
    );
    expect(
      const StatementFilter(
        issuesOnly: false,
      ).apply(store.statements, store.isAccepted).map((e) => e.sql),
      contains(sql),
    );
  });

  group('sort', () {
    // recipes: 4 runs at 10 ms after a slow first; steps: 20 runs at 1 ms;
    // photos: clean, 50 runs at 5 ms.
    setUp(() {
      store = InspectorStore(throttle: Duration.zero, now: () => t0)
        ..addReport(report('SELECT * FROM recipes', issues: [scan('recipes')]))
        ..addReport(
          report('SELECT * FROM steps', tables: ['steps'], issues: [sort]),
        )
        ..addReport(report('SELECT * FROM photos', tables: ['photos']));
      runs(store, 'SELECT * FROM recipes', ms: 300);
      runs(store, 'SELECT * FROM recipes', n: 4, ms: 10);
      runs(store, 'SELECT * FROM steps', n: 20, ms: 1);
      runs(store, 'SELECT * FROM photos', n: 50, ms: 5);
      // Seen last.
      store.addRun(
        QueryRun(
          sql: 'SELECT * FROM steps',
          kind: RunKind.select,
          startedAt: t0.add(const Duration(hours: 1)),
          duration: const Duration(milliseconds: 1),
        ),
      );
    });

    List<String> sorted(StatementSort sort) => [
      for (final e in StatementFilter(
        issuesOnly: false,
        sort: sort,
      ).apply(store.statements, store.isAccepted))
        e.sql,
    ];

    test('impact: open issues first, then runs × typical time', () {
      // recipes 5 × 10 ms = 50 ms beats steps 21 × 1 ms; photos is clean.
      expect(sorted(StatementSort.impact), [
        'SELECT * FROM recipes',
        'SELECT * FROM steps',
        'SELECT * FROM photos',
      ]);
    });

    test('impact puts accepted statements with the clean ones', () {
      store.accept('SELECT * FROM recipes');
      expect(sorted(StatementSort.impact).first, 'SELECT * FROM steps');
    });

    test('newest and most runs', () {
      expect(sorted(StatementSort.newest).first, 'SELECT * FROM steps');
      expect(sorted(StatementSort.mostRuns), [
        'SELECT * FROM photos',
        'SELECT * FROM steps',
        'SELECT * FROM recipes',
      ]);
    });

    test('impact is the default', () {
      expect(const StatementFilter().sort, StatementSort.impact);
    });
  });
}
