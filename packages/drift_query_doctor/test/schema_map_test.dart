import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/test_db.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late TestDb db;
  late SchemaMap schema;

  setUp(() async {
    db = TestDb(NativeDatabase.memory());
    // A table drift's generated code does not know about.
    await db.customStatement(
      'CREATE TABLE audit (id INTEGER PRIMARY KEY, item_id INTEGER '
      'REFERENCES items (id), note TEXT)',
    );
    schema = await SchemaMap.read(db);
  });
  tearDown(() => db.close());

  SchemaTable table(String name) =>
      schema.tables.singleWhere((t) => t.name == name);

  test('reads tables, including ones made with customStatement', () {
    expect(schema.tables.map((t) => t.name), [
      'audit',
      'items',
      'statuses',
      'tags',
    ]);
  });

  test('reads columns, indexes and foreign keys', () {
    final items = table('items');
    expect(items.columns.map((c) => (c.name, c.type, c.primaryKey)), [
      ('id', 'INTEGER', 1),
      ('category', 'TEXT', 0),
      ('title', 'TEXT', 0),
    ]);
    expect(items.indexes.single.name, 'items_category');
    expect(items.indexes.single.columns, ['category']);

    final fk = table('tags').foreignKeys.single;
    expect((fk.from, fk.table, fk.to), ('item_id', 'items', 'id'));
    expect(table('statuses').indexes.single.origin, 'pk');
  });

  test('toMermaid draws an erDiagram with keys and relations', () {
    final mermaid = schema.toMermaid();
    expect(mermaid, startsWith('erDiagram\n'));
    expect(mermaid, contains('    INTEGER id PK\n'));
    expect(mermaid, contains('    TEXT category\n'));
    expect(mermaid, isNot(contains('index')));
    expect(mermaid, contains('    INTEGER item_id FK\n'));
    expect(mermaid, contains('  tags }o--|| items : "item_id -> id"\n'));
    expect(mermaid, contains('  audit }o--|| items : "item_id -> id"\n'));
  });

  test('toMermaid links connect tables without foreign keys', () {
    final mermaid = schema.toMermaid(
      links: {'statuses.code': 'items.category'},
    );
    expect(mermaid, contains('  statuses }o..|| items : "code -> category"\n'));
    // Declared foreign keys stay solid.
    expect(mermaid, contains('  tags }o--|| items : "item_id -> id"\n'));
    expect(
      () => schema.toMermaid(links: {'nope.x': 'items.id'}),
      throwsArgumentError,
    );
    expect(
      () => schema.toMermaid(links: {'items': 'tags.id'}),
      throwsArgumentError,
    );
  });

  test('toJson has a stable shape', () {
    final json = schema.toJson();
    final items = (json['tables']! as List).cast<Map>().singleWhere(
      (t) => t['name'] == 'items',
    );
    expect(items.keys, ['name', 'columns', 'indexes', 'foreignKeys']);
    expect(items['indexes'], [
      {
        'name': 'items_category',
        'columns': ['category'],
        'unique': false,
        'origin': 'c',
      },
    ]);
  });

  group('QueryDoctorReport', () {
    test('groups issues by table and suggests indexes', () async {
      final doctor = QueryDoctor(QueryDoctorOptions(onIssue: (_) {}));
      await db.runWithInterceptor(interceptor: doctor, () async {
        await (db.select(db.items)..where((t) => t.title.equals('x'))).get();
        await db
            .customSelect(
              'SELECT * FROM items JOIN tags ON tags.label = items.title',
            )
            .get();
        // Uses items_category, then sorts: a sort-only issue.
        await db
            .customSelect(
              "SELECT * FROM items WHERE category = 'a' ORDER BY title",
            )
            .get();
      });

      final report = QueryDoctorReport(
        schema: schema,
        reports: doctor.reports,
        includeTests: true,
      );
      expect(report.byTable().keys, containsAll(['items', 'tags']));
      // Firm (automatic index) first, then candidates. items_category does
      // not cover (category, title): it would still sort.
      expect(report.suggestedIndexes.map((s) => s.toString()), [
        'CREATE INDEX tags_label ON tags (label);',
        'CREATE INDEX items_title ON items (title); -- candidate',
        'CREATE INDEX items_category_title ON items (category, title); '
            '-- candidate',
      ]);

      final md = report.toMarkdown();
      expect(md, contains('```mermaid\nerDiagram'));
      expect(md, contains('Tables with new issues: `items`, `tags`.'));
      expect(md, contains('### `items`'));
      expect(md, contains('SCAN items'));
      expect(md, contains('## Suggested indexes'));
      expect(md, contains('-- Candidates read from WHERE / ORDER BY'));
      expect(report.toJson().keys, [
        'version',
        'summary',
        'newIssues',
        'knownIssues',
        'cleanStatements',
        'insertStatements',
        'testStatements',
        'suggestedIndexes',
        'schema',
      ]);
    });
  });

  group('app first', () {
    QueryReport scan(String table, String callSite) => QueryReport(
      sql: 'SELECT * FROM $table WHERE title = ?',
      plan: [PlanRow(id: 2, parent: 0, detail: 'SCAN $table')],
      issues: [
        QueryIssue(kind: IssueKind.fullScan, table: table, detail: 'SCAN'),
      ],
      tables: [table],
      callSite: callSite,
    );

    test('test call sites are listed apart and never count', () {
      final reports = [
        scan('items', 'ItemsDao.find (package:app/items_dao.dart 3:1)'),
        scan('tags', 'main (test/tags_test.dart 9:5)'),
        scan('statuses', 'run (integration_test/app_test.dart 1:1)'),
      ];
      final report = QueryDoctorReport(schema: schema, reports: reports);
      expect(report.newReports.map((r) => r.tables.single), ['items']);
      expect(report.testReports, hasLength(2));
      expect(report.summary['testStatements'], 2);
      expect(report.summary['tablesWithNewIssues'], ['items']);
      expect(report.toJson()['testStatements'], hasLength(2));
      final md = report.toMarkdown();
      expect(md, contains('2 statements with issues ran only from test'));
      expect(md, contains('## From test code only (not counted)'));

      final all = QueryDoctorReport(
        schema: schema,
        reports: reports,
        includeTests: true,
      );
      expect(all.newReports, hasLength(3));
      expect(all.testReports, isEmpty);
    });

    test('only test issues: no new issues, nothing to fail on', () {
      final report = QueryDoctorReport(
        schema: schema,
        reports: [scan('tags', 'main (test/tags_test.dart 9:5)')],
      );
      expect(report.hasNewIssues, isFalse);
    });
  });

  group('boolean columns', () {
    late SchemaMap flags;
    setUp(() async {
      final raw = sqlite3.openInMemory()
        ..execute('''
          CREATE TABLE recipes (
            id INTEGER PRIMARY KEY,
            synced INTEGER NOT NULL DEFAULT 0
              CHECK ("synced" IN (0, 1)),
            archived BOOLEAN,
            kind TEXT,
            count INTEGER CHECK (count IN (0, 1, 2))
          );
        ''');
      addTearDown(raw.close);
      flags = await SchemaMap.readWith(
        (sql, args) async => [...raw.select(sql, args)],
      );
    });

    test('found from drift CHECK constraints and BOOLEAN types', () {
      final columns = {
        for (final c in flags.tables.single.columns) c.name: c.boolean,
      };
      expect(columns, {
        'id': false,
        'synced': true,
        'archived': true,
        'kind': false,
        'count': false,
      });
      final back = SchemaMap.fromJson(flags.toJson());
      expect(back.tables.single.columns[1].boolean, isTrue);
    });

    test('a candidate on one is low value, though drift sends ?', () {
      final report = QueryDoctorReport(
        schema: flags,
        reports: const [
          QueryReport(
            sql: 'SELECT * FROM "recipes" WHERE "synced" = ?',
            plan: [PlanRow(id: 2, parent: 0, detail: 'SCAN recipes')],
            issues: [
              QueryIssue(
                kind: IssueKind.fullScan,
                table: 'recipes',
                detail: 'SCAN recipes',
              ),
            ],
            tables: ['recipes'],
          ),
        ],
      );
      expect(report.suggestedIndexes.single.lowValue, 'boolean column synced');
    });
  });
}
