import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

final _t0 = DateTime.utc(2026, 1, 1, 12);

QueryRun _run(
  String sql, {
  int at = 0,
  int ms = 1,
  String? error,
  RunKind kind = RunKind.select,
}) => QueryRun(
  sql: sql,
  kind: kind,
  startedAt: _t0.add(Duration(seconds: at)),
  duration: Duration(milliseconds: ms),
  error: error,
);

QueryReport _report(
  String sql, {
  bool issue = false,
  String callSite = 'loadRecipes (package:cookbook/recipes_dao.dart 12:5)',
}) => QueryReport(
  sql: sql,
  plan: const [PlanRow(id: 2, parent: 0, detail: 'SCAN recipes')],
  issues: [
    if (issue)
      const QueryIssue(
        kind: IssueKind.fullScan,
        table: 'recipes',
        detail: 'SCAN recipes',
      ),
  ],
  tables: const ['recipes'],
  callSite: callSite,
);

const _testSite = 'main.<fn> (test/recipes_dao_test.dart 30:7)';

void main() {
  late DateTime now;
  late InspectorStore store;

  setUp(() {
    now = _t0;
    store = InspectorStore(throttle: Duration.zero, now: () => now);
  });

  group('runs', () {
    test('count, total, max and average time per statement', () {
      store
        ..addRun(_run('SELECT * FROM recipes', ms: 4))
        ..addRun(_run('SELECT * FROM recipes', at: 1, ms: 10))
        ..addRun(_run('SELECT * FROM steps', at: 2, ms: 1));
      final e = store['SELECT * FROM recipes']!;
      expect(e.runs, 2);
      expect(e.totalTime, const Duration(milliseconds: 14));
      expect(e.maxTime, const Duration(milliseconds: 10));
      expect(e.averageTime, const Duration(milliseconds: 7));
      expect(store.statements, hasLength(2));
    });

    test('count errors', () {
      store
        ..addRun(_run('SELECT * FROM units'))
        ..addRun(_run('SELECT * FROM units', at: 1, error: 'no such table'));
      expect(store['SELECT * FROM units']!.errors, 1);
    });

    test('are newest first and capped at maxRuns', () {
      store = InspectorStore(maxRuns: 3, throttle: Duration.zero);
      for (var i = 0; i < 5; i++) {
        store.addRun(_run('SELECT $i', at: i));
      }
      expect(
        [for (final r in store.runs) r.sql],
        ['SELECT 4', 'SELECT 3', 'SELECT 2'],
      );
      // Statements are capped separately.
      expect(store.statements, hasLength(5));
    });
  });

  group('reports', () {
    test('merge into the entry of their statement, in either order', () {
      store
        ..addReport(_report('SELECT * FROM recipes', issue: true))
        ..addRun(_run('SELECT * FROM recipes'))
        ..addRun(_run('SELECT * FROM steps'))
        ..addReport(_report('SELECT * FROM steps'));
      expect(store['SELECT * FROM recipes']!.runs, 1);
      expect(store['SELECT * FROM recipes']!.hasIssues, isTrue);
      expect(store['SELECT * FROM steps']!.report, isNotNull);
      expect(store['SELECT * FROM steps']!.hasIssues, isFalse);
    });

    test('from app code replaces one from test code, not the reverse', () {
      const sql = 'SELECT * FROM reviews';
      store.addReport(_report(sql, issue: true, callSite: _testSite));
      expect(store[sql]!.isTest, isTrue);
      expect(store.issueCount, 0);

      store.addReport(_report(sql, issue: true));
      expect(store[sql]!.isTest, isFalse);
      expect(store.issueCount, 1);

      store.addReport(_report(sql, issue: true, callSite: _testSite));
      expect(store[sql]!.isTest, isFalse);
    });

    test('build a QueryDoctorReport that counts app code only', () {
      store
        ..addReport(_report('SELECT * FROM recipes', issue: true))
        ..addReport(
          _report('SELECT * FROM pantry', issue: true, callSite: _testSite),
        )
        ..addRun(_run('SELECT 1'));
      final report = store.report();
      expect(report.reports, hasLength(2));
      expect(report.newReports.map((r) => r.sql), ['SELECT * FROM recipes']);
      expect(report.testReports.map((r) => r.sql), ['SELECT * FROM pantry']);
      expect(store.report(includeTests: true).newReports, hasLength(2));
    });
  });

  test('statements: issues first, then most recently seen', () {
    store
      ..addRun(_run('SELECT * FROM steps', at: 1))
      ..addRun(_run('SELECT * FROM photos', at: 3))
      ..addRun(_run('SELECT * FROM recipes', at: 2));
    now = _t0;
    store.addReport(_report('SELECT * FROM recipes', issue: true));
    expect(
      [for (final e in store.statements) e.sql],
      ['SELECT * FROM recipes', 'SELECT * FROM photos', 'SELECT * FROM steps'],
    );
  });

  test('past maxStatements, the oldest clean statement goes first', () {
    store = InspectorStore(maxStatements: 2, throttle: Duration.zero);
    store
      ..addRun(_run('SELECT * FROM recipes', at: 0))
      ..addReport(_report('SELECT * FROM recipes', issue: true))
      ..addRun(_run('SELECT * FROM steps', at: 1))
      ..addRun(_run('SELECT * FROM photos', at: 2));
    expect(store['SELECT * FROM steps'], isNull);
    expect(store['SELECT * FROM recipes'], isNotNull);
    expect(store['SELECT * FROM photos'], isNotNull);
  });

  test('past maxStatements with only issues left, the oldest goes', () {
    store = InspectorStore(maxStatements: 1, throttle: Duration.zero);
    now = _t0;
    store.addReport(_report('SELECT * FROM recipes', issue: true));
    now = _t0.add(const Duration(seconds: 1));
    store.addReport(_report('SELECT * FROM steps', issue: true));
    expect([for (final e in store.statements) e.sql], ['SELECT * FROM steps']);
  });

  test('clear forgets everything and calls onClear', () {
    var cleared = 0;
    store
      ..onClear = (() => cleared++)
      ..addRun(_run('SELECT * FROM comments'))
      ..addReport(_report('SELECT * FROM comments', issue: true))
      ..clear();
    expect(store.statements, isEmpty);
    expect(store.runs, isEmpty);
    expect(store.issueCount, 0);
    expect(cleared, 1);
  });

  test('changes fire at most once per throttle', () {
    fakeAsync((async) {
      final store = InspectorStore(throttle: const Duration(milliseconds: 16));
      var events = 0;
      store.changes.listen((_) => events++);

      for (var i = 0; i < 10; i++) {
        store.addRun(_run('SELECT $i'));
      }
      async.elapse(const Duration(milliseconds: 15));
      expect(events, 0);
      async.elapse(const Duration(milliseconds: 1));
      expect(events, 1);

      store.addRun(_run('SELECT 1'));
      async.elapse(const Duration(milliseconds: 16));
      expect(events, 2);

      async.elapse(const Duration(seconds: 1));
      expect(events, 2);
    });
  });

  test('dispose closes changes and cancels a pending event', () {
    fakeAsync((async) {
      final store = InspectorStore();
      var events = 0, done = false;
      store.changes.listen((_) => events++, onDone: () => done = true);
      store
        ..addRun(_run('SELECT 1'))
        ..dispose();
      store.addRun(_run('SELECT 2'));
      async.elapse(const Duration(seconds: 1));
      expect(events, 0);
      expect(done, isTrue);
    });
  });

  group('timings', () {
    test('typical is the median after the first run', () {
      const sql = 'SELECT * FROM recipes';
      store.addRun(_run(sql, ms: 200)); // pays for the plan check
      expect(store[sql]!.typicalTime, isNull);
      expect(store[sql]!.firstTime, const Duration(milliseconds: 200));
      expect(store[sql]!.maxIsFirst, isTrue);

      for (final ms in [3, 9, 4]) {
        store.addRun(_run(sql, ms: ms));
      }
      final e = store[sql]!;
      expect(e.typicalTime, const Duration(milliseconds: 4));
      expect(e.maxTime, const Duration(milliseconds: 200));
      expect(e.maxIsFirst, isTrue);
      expect(e.impact, const Duration(milliseconds: 16));

      store.addRun(_run(sql, ms: 5));
      expect(store[sql]!.typicalTime, const Duration(microseconds: 4500));

      store.addRun(_run(sql, ms: 500));
      expect(store[sql]!.maxIsFirst, isFalse);
    });

    test('keeps the last keptTimes later runs', () {
      const sql = 'SELECT * FROM steps';
      store.addRun(_run(sql, ms: 1));
      for (var i = 0; i < StatementEntry.keptTimes + 20; i++) {
        store.addRun(_run(sql, ms: i < 20 ? 100 : 2));
      }
      final e = store[sql]!;
      expect(e.laterTimes, hasLength(StatementEntry.keptTimes));
      expect(e.typicalTime, const Duration(milliseconds: 2));
      expect(e.runs, StatementEntry.keptTimes + 21);
    });

    test('a report keeps the timings', () {
      const sql = 'SELECT * FROM photos';
      store
        ..addRun(_run(sql, ms: 50))
        ..addRun(_run(sql, ms: 2))
        ..addReport(_report(sql));
      expect(store[sql]!.typicalTime, const Duration(milliseconds: 2));
      expect(store[sql]!.firstTime, const Duration(milliseconds: 50));
    });
  });

  group('accepting issues', () {
    const sql = 'SELECT * FROM recipes';

    test('hides them from the badge and makes them known', () {
      store.addReport(_report(sql, issue: true));
      expect(store.issueCount, 1);
      store.accept(sql);
      expect(store.isAccepted(store[sql]!), isTrue);
      expect(store.issueCount, 0);
      expect(store.report().knownReports.single.sql, sql);
      expect(store.report().newReports, isEmpty);

      store.unaccept(sql);
      expect(store.isAccepted(store[sql]!), isFalse);
      expect(store.issueCount, 1);
    });

    test('a clean statement is never accepted', () {
      store
        ..addReport(_report(sql))
        ..accept(sql);
      expect(store.isAccepted(store[sql]!), isFalse);
      expect(store.baseline.entries, isEmpty);
    });

    test('clear keeps the baseline', () {
      store
        ..addReport(_report(sql, issue: true))
        ..accept(sql)
        ..clear();
      expect(store.baseline.entries, hasLength(1));
      store.addReport(_report(sql, issue: true));
      expect(store.isAccepted(store[sql]!), isTrue);
    });
  });
}
