import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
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

  test('toMermaid draws an erDiagram with keys, indexes and relations', () {
    final mermaid = schema.toMermaid();
    expect(mermaid, startsWith('erDiagram\n'));
    expect(mermaid, contains('    INTEGER id PK\n'));
    expect(mermaid, contains('    TEXT category "index: items_category"\n'));
    expect(mermaid, contains('    INTEGER item_id FK\n'));
    expect(mermaid, contains('  tags }o--|| items : "item_id -> id"\n'));
    expect(mermaid, contains('  audit }o--|| items : "item_id -> id"\n'));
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

      final report = QueryDoctorReport(schema: schema, reports: doctor.reports);
      expect(report.byTable.keys, containsAll(['items', 'tags']));
      expect(report.suggestedIndexes, [
        'CREATE INDEX tags_label ON tags (label);',
      ]);

      final md = report.toMarkdown();
      expect(md, contains('```mermaid\nerDiagram'));
      expect(md, contains('Tables with issues: `items`, `tags`.'));
      expect(md, contains('### `items`'));
      expect(md, contains('SCAN items'));
      expect(md, contains('## Suggested indexes'));
      expect(report.toJson().keys, ['schema', 'issues', 'suggestedIndexes']);
    });

    test('suggestIndex handles several columns and ignores other kinds', () {
      expect(
        QueryDoctorReport.suggestIndex(
          const QueryIssue(
            kind: IssueKind.automaticIndex,
            table: 'b',
            detail:
                'SEARCH b USING AUTOMATIC PARTIAL COVERING INDEX '
                '(label=? AND kind>?)',
          ),
        ),
        'CREATE INDEX b_label_kind ON b (label, kind);',
      );
      expect(
        QueryDoctorReport.suggestIndex(
          const QueryIssue(
            kind: IssueKind.fullScan,
            table: 'b',
            detail: 'SCAN b',
          ),
        ),
        isNull,
      );
    });
  });
}
