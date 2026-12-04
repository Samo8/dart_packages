import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:stack_trace/stack_trace.dart';
import 'package:test/test.dart';

import 'support/test_db.dart';

void main() {
  // Tests open several in-memory databases on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late TestDb db;
  late List<QueryReport> reports;

  TestDb open([QueryDoctorOptions? options]) {
    reports = [];
    return TestDb(
      NativeDatabase.memory().withQueryDoctor(
        QueryDoctorOptions(
          allowTables: options?.allowTables ?? const {},
          checkWrites: options?.checkWrites ?? true,
          onIssue: reports.add,
        ),
      ),
    );
  }

  Future<void> seed(TestDb db) async {
    final id = await db
        .into(db.items)
        .insert(ItemsCompanion.insert(category: 'a', title: 'first'));
    await db.into(db.tags).insert(TagsCompanion.insert(itemId: id, label: 'x'));
    await db
        .into(db.statuses)
        .insert(StatusesCompanion.insert(code: 'o', name: 'open'));
  }

  Set<(IssueKind, String?)> issuesOf(QueryReport r) => {
    for (final i in r.issues) (i.kind, i.table),
  };

  setUp(() async {
    db = open();
    await seed(db);
    reports.clear();
  });
  tearDown(() => db.close());

  group('QueryDoctor', () {
    test('primary key and indexed lookups have no issues', () async {
      await (db.select(db.items)..where((t) => t.id.equals(1))).get();
      await (db.select(db.items)..where((t) => t.category.equals('a'))).get();
      expect(reports, isEmpty);
    });

    test('filter on an unindexed column is a full scan', () async {
      await (db.select(db.items)..where((t) => t.title.equals('x'))).get();
      expect(reports, hasLength(1));
      expect(issuesOf(reports.single), {(IssueKind.fullScan, 'items')});
      expect(reports.single.sql, contains('"title" = ?'));
    });

    test('ORDER BY an unindexed column adds a temp B-tree', () async {
      await (db.select(
        db.items,
      )..orderBy([(t) => OrderingTerm(expression: t.title)])).get();
      expect(issuesOf(reports.single), {
        (IssueKind.fullScan, 'items'),
        (IssueKind.tempBTree, null),
      });
    });

    test('join with an aliased table reports the real table', () async {
      final t = db.alias(db.tags, 't');
      await (db.select(db.items).join([
        innerJoin(t, t.itemId.equalsExp(db.items.id)),
      ])..where(db.items.category.equals('a'))).get();
      expect(
        reports.expand((r) => r.issues).map((i) => i.table),
        contains('tags'),
      );
    });

    test('each distinct statement is reported once', () async {
      for (var i = 0; i < 3; i++) {
        await (db.select(db.items)..where((t) => t.title.equals('$i'))).get();
      }
      expect(reports, hasLength(1));
    });

    test('queries inside transactions are checked', () async {
      await db.transaction(() async {
        await (db.select(db.items)..where((t) => t.title.equals('x'))).get();
      });
      expect(reports, hasLength(1));
    });

    test('customSelect is checked', () async {
      await db
          .customSelect(
            'SELECT * FROM tags WHERE label = ?',
            variables: [Variable.withString('x')],
          )
          .get();
      expect(issuesOf(reports.single), {(IssueKind.fullScan, 'tags')});
    });

    test('stream queries are checked', () async {
      await (db.select(
        db.tags,
      )..where((t) => t.itemId.equals(1))).watch().first;
      expect(issuesOf(reports.single), {(IssueKind.fullScan, 'tags')});
    });

    test('UPDATE and DELETE are checked unless checkWrites is off', () async {
      await (db.update(db.items)..where((t) => t.title.equals('x'))).write(
        const ItemsCompanion(category: Value('b')),
      );
      await (db.delete(db.tags)..where((t) => t.label.equals('x'))).go();
      expect(reports.map(issuesOf), [
        {(IssueKind.fullScan, 'items')},
        {(IssueKind.fullScan, 'tags')},
      ]);

      await db.close();
      db = open(const QueryDoctorOptions(checkWrites: false));
      await (db.delete(db.tags)..where((t) => t.label.equals('x'))).go();
      expect(reports, isEmpty);
    });

    test('onQuery sees every statement once, clean ones too', () async {
      final seen = <QueryReport>[];
      final other = TestDb(
        NativeDatabase.memory().withQueryDoctor(
          QueryDoctorOptions(onIssue: (_) {}, onQuery: seen.add),
        ),
      );
      addTearDown(other.close);
      for (var i = 0; i < 2; i++) {
        await (other.select(
          other.items,
        )..where((t) => t.category.equals('a'))).get();
      }
      final t = other.alias(other.tags, 't');
      await (other.select(other.items).join([
        innerJoin(t, t.itemId.equalsExp(other.items.id)),
      ])..where(other.items.category.equals('a'))).get();

      final selects = seen.where((r) => r.sql.startsWith('SELECT')).toList();
      expect(
        selects.map(
          (r) =>
              '${r.issues.isEmpty ? 'clean' : 'issues'} '
              '${r.tables.join(',')}',
        ),
        ['clean items', 'issues items,tags'],
      );
    });

    test('reads of sqlite_master are not reported', () async {
      await db
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'index' ORDER BY name",
          )
          .get();
      expect(reports, isEmpty);
    });

    test('stacked doctors do not report each other', () async {
      // db already has a doctor; expectNoFullScans adds a second one, whose
      // EXPLAIN and table lookup go through the first.
      await expectLater(
        expectNoFullScans(
          db,
          () => (db.select(db.items)..where((t) => t.title.equals('x'))).get(),
        ),
        throwsA(isA<QueryDoctorFailure>()),
      );
      expect(reports.map((r) => r.sql), [contains('"title" = ?')]);
    });

    test('allowTables silences small lookup tables', () async {
      await db.close();
      db = open(const QueryDoctorOptions(allowTables: {'statuses'}));
      await db.select(db.statuses).get();
      expect(reports, isEmpty);
    });

    test('report names the call site and prints the plan', () async {
      await (db.select(db.items)..where((t) => t.title.equals('x'))).get();
      final report = reports.single;
      expect(report.callSite, contains('query_doctor_test.dart'));
      expect(report.toString(), contains('SCAN items'));
      expect(report.toJson()['issues'], [
        {'kind': 'fullScan', 'table': 'items', 'detail': 'SCAN items'},
      ]);
    });

    test('call site under Chain.capture, as flutter_test runs tests', () async {
      await Chain.capture(() async {
        await (db.select(db.items)..where((t) => t.title.equals('x'))).get();
      });
      final callSite = reports.single.callSite!;
      expect(callSite, contains('query_doctor_test.dart'));
      expect(callSite, isNot(contains('stack_trace')));
    });

    test('callSitePackage picks the first frame from that package', () async {
      final picked = <QueryReport>[];
      final other = TestDb(
        NativeDatabase.memory().withQueryDoctor(
          // Any package on the stack works; test_api always is, below the
          // test body, and is otherwise skipped.
          QueryDoctorOptions(callSitePackage: 'test_api', onIssue: picked.add),
        ),
      );
      addTearDown(other.close);
      await (other.select(
        other.items,
      )..where((t) => t.title.equals('x'))).get();
      expect(picked.single.callSite, contains('package:test_api/'));
    });
  });

  group('expectNoFullScans', () {
    late TestDb plain;
    setUp(() async {
      plain = TestDb(NativeDatabase.memory());
      await seed(plain);
    });
    tearDown(() => plain.close());

    test('passes and returns the result for indexed queries', () async {
      final rows = await expectNoFullScans(
        plain,
        () => (plain.select(
          plain.items,
        )..where((t) => t.category.equals('a'))).get(),
      );
      expect(rows, hasLength(1));
    });

    test('throws with the SQL and plan for a full scan', () async {
      await expectLater(
        expectNoFullScans(
          plain,
          () => (plain.select(
            plain.items,
          )..where((t) => t.title.equals('x'))).get(),
        ),
        throwsA(
          isA<QueryDoctorFailure>().having(
            (f) => f.toString(),
            'message',
            allOf(contains('"title" = ?'), contains('SCAN items')),
          ),
        ),
      );
    });

    test('allowTables and checks narrow what fails', () async {
      await expectNoFullScans(
        plain,
        () => plain.select(plain.statuses).get(),
        allowTables: {'statuses'},
      );
      await expectNoFullScans(
        plain,
        () => (plain.select(
          plain.items,
        )..orderBy([(t) => OrderingTerm(expression: t.title)])).get(),
        checks: {IssueKind.automaticIndex},
      );
    });

    test('queries outside the block are not checked', () async {
      await expectNoFullScans(plain, () async {});
      await (plain.select(
        plain.items,
      )..where((t) => t.title.equals('x'))).get();
    });
  });
}
