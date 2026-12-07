import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:stack_trace/stack_trace.dart';
import 'package:test/test.dart';

import 'support/test_db.dart';

const _sql = 'SELECT * FROM items WHERE title = ?';

/// The line of this file that holds [marker], as a call site shows it.
String _line(String marker) {
  final lines = File('test/stream_test.dart').readAsLinesSync();
  return 'test/stream_test.dart ${lines.indexWhere((l) => l.contains(marker)) + 1}:';
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late TestDb db;
  late List<QueryReport> queries;

  setUp(() {
    queries = [];
    db = TestDb(
      NativeDatabase.memory().withQueryDoctor(
        QueryDoctorOptions(onIssue: (_) {}, onQuery: queries.add),
      ),
    );
  });

  tearDown(() => db.close());

  Stream<List<QueryRow>> watchTitled(String title) => db
      .customSelect(
        _sql,
        variables: [Variable.withString(title)],
        readsFrom: {db.items},
      )
      .watch();

  /// Listens to [stream], inserts a row so drift re-runs the query, and
  /// returns how many results arrived.
  Future<int> listenAndInsert(Stream<List<QueryRow>> stream) async {
    var results = 0;
    final sub = stream.listen((_) => results++);
    await pumpEventQueue();
    await db
        .into(db.items)
        .insert(ItemsCompanion.insert(category: 'soup', title: 'Lentil soup'));
    await pumpEventQueue();
    await sub.cancel();
    return results;
  }

  QueryReport reportOf(String sql) => queries.singleWhere((r) => r.sql == sql);

  group('a watch() query', () {
    test('is marked as a stream query, also after a re-run', () async {
      expect(await listenAndInsert(watchTitled('Lentil soup')), 2);
      final report = reportOf(_sql);
      expect(report.isStream, isTrue);
      expect(report.callSiteKind, 'stream');
      // No app frame on the stack: labelled as a stream query.
      expect(report.callSite, isNull);
      expect(report.callSiteLabel, QueryReport.streamLabel);
    });

    test('is still a stream query with async stack chains on', () async {
      // Chains add the test's own frames after drift's stream store, as
      // flutter_test does. They must not count as the call site.
      await Chain.capture(
        () async => listenAndInsert(watchTitled('Lentil soup')),
      );
      final report = reportOf(_sql);
      expect(report.isStream, isTrue);
      expect(report.callSite, isNull);
    });

    test('made with traced() gets the line that called watch()', () async {
      final stream = watchTitled('Lentil soup').traced(); // the call site
      expect(await listenAndInsert(stream), 2);
      final report = reportOf(_sql);
      expect(report.isStream, isTrue);
      expect(report.callSite, contains(_line('// the call site')));
    });

    test('keeps its traced call site for runs after a reset', () async {
      final doctor = QueryDoctor(
        QueryDoctorOptions(onIssue: (_) {}, onQuery: queries.add),
      );
      final db = TestDb(NativeDatabase.memory().interceptWith(doctor));
      addTearDown(db.close);
      final sub = db
          .customSelect(
            _sql,
            variables: [Variable.withString('x')],
            readsFrom: {db.items},
          )
          .watch()
          .traced() // traced here
          .listen((_) {});
      await pumpEventQueue();
      expect(queries.last.callSite, contains(_line('// traced here')));

      // Checked again on the next run: a re-run after an insert, which
      // drift's stream store makes with no app frame and no trace.
      doctor.reset();
      queries.clear();
      await db
          .into(db.items)
          .insert(ItemsCompanion.insert(category: 'bread', title: 'x'));
      await pumpEventQueue();
      await sub.cancel();
      // The INSERT is recorded too; the re-run is the SELECT.
      final rerun = reportOf(_sql);
      expect(rerun.isStream, isTrue);
      expect(rerun.callSite, contains(_line('// traced here')));
    });

    test('does not lend its call site to queries its listener runs', () async {
      final sub = watchTitled('x').traced().listen((_) async {
        await db
            .customSelect(
              'SELECT * FROM tags WHERE label = ?',
              variables: [Variable.withString('vegan')],
            )
            .get();
      });
      await pumpEventQueue();
      await sub.cancel();
      final inner = reportOf('SELECT * FROM tags WHERE label = ?');
      expect(inner.isStream, isFalse);
      expect(inner.callSite, contains('stream_test.dart'));
      expect(inner.callSite, isNot(contains(_line('// the call site'))));
    });
  });

  test('a get() is not a stream query', () async {
    await db.customSelect(_sql, variables: [Variable.withString('x')]).get();
    expect(reportOf(_sql).isStream, isFalse);
    // Run from this test file, so test code.
    expect(reportOf(_sql).callSiteKind, 'test');
  });

  group('reports label a stream query without a call site', () {
    const stream = QueryReport(
      sql: _sql,
      plan: [PlanRow(id: 2, parent: 0, detail: 'SCAN items')],
      issues: [
        QueryIssue(
          kind: IssueKind.fullScan,
          table: 'items',
          detail: 'SCAN items',
        ),
      ],
      tables: ['items'],
      isStream: true,
    );

    test('in JSON, and reads it back', () {
      final json = stream.toJson();
      expect(json['callSiteKind'], 'stream');
      final back = QueryReport.fromJson(
        jsonDecode(jsonEncode(json)) as Map<String, Object?>,
      );
      expect(back.isStream, isTrue);
      expect(back.callSite, isNull);
    });

    test('in Markdown, the HTML page and toString', () {
      final report = QueryDoctorReport(
        schema: const SchemaMap([]),
        reports: [stream],
      );
      expect(report.toMarkdown(), contains(QueryReport.streamLabel));
      final html = report.toHtml();
      expect(html, contains('"stream":true'));
      expect(html, contains(QueryReport.streamLabel));
      expect('$stream', contains('At: ${QueryReport.streamLabel}'));
    });

    test('a traced one shows its call site, marked as a stream', () {
      final traced = stream.withIssues(stream.issues);
      final at = QueryReport(
        sql: traced.sql,
        plan: traced.plan,
        issues: traced.issues,
        tables: traced.tables,
        isStream: true,
        callSite: 'RecipesDao.watchAll (package:cookbook/dao.dart 9:3)',
      );
      final md = QueryDoctorReport(
        schema: const SchemaMap([]),
        reports: [at],
      ).toMarkdown();
      expect(md, contains('at `${at.callSite}` (stream)'));
      expect(at.toJson()['callSiteKind'], 'stream');
    });
  });
}
