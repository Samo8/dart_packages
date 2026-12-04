import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:test/test.dart';

void main() {
  String? fromSql(String sql) => IndexSuggestion.fromSql(sql)?.toString();

  group('fromSql: candidates from drift SQL', () {
    test('equality then ORDER BY, as in the trial app', () {
      expect(
        fromSql(
          'SELECT * FROM "steps" WHERE "recipe_id" = ? '
          'ORDER BY "created_at" DESC;',
        ),
        'CREATE INDEX steps_recipe_id_created_at '
        'ON steps (recipe_id, created_at); -- candidate',
      );
    });

    test('IN and IS count as equality; ranges are left out', () {
      expect(
        fromSql(
          'SELECT * FROM "t" WHERE "a" IN (?, ?) AND "b" > ? '
          'AND "c" IS NULL AND "d" != ?',
        ),
        'CREATE INDEX t_a_c ON t (a, c); -- candidate',
      );
    });

    test('ORDER BY alone, qualified names and LIMIT', () {
      expect(
        fromSql(
          'SELECT * FROM "t" "t0" ORDER BY "t0"."x" ASC, "t0"."y" LIMIT 5',
        ),
        'CREATE INDEX t_x_y ON t (x, y); -- candidate',
      );
    });

    test('ORDER BY stops at the first expression', () {
      expect(
        fromSql('SELECT * FROM t WHERE a = ? ORDER BY b, lower(c), d'),
        'CREATE INDEX t_a_b ON t (a, b); -- candidate',
      );
    });

    test('UPDATE and DELETE', () {
      expect(
        fromSql('UPDATE "t" SET "x" = ? WHERE "y" = ?;'),
        'CREATE INDEX t_y ON t (y); -- candidate',
      );
      expect(
        fromSql('DELETE FROM "t" WHERE "y" = ?;'),
        'CREATE INDEX t_y ON t (y); -- candidate',
      );
    });

    test('keywords inside string literals do not matter', () {
      expect(
        fromSql("SELECT * FROM t WHERE a = 'x OR y' AND b = ?"),
        'CREATE INDEX t_a_b ON t (a, b); -- candidate',
      );
    });

    test('nothing for OR, functions, joins, subqueries or no columns', () {
      for (final sql in [
        'SELECT * FROM t WHERE a = ? OR b = ?',
        'SELECT * FROM t WHERE lower(a) = ?',
        'SELECT * FROM t WHERE (a = ? AND b = ?)',
        'SELECT * FROM a JOIN b ON b.a_id = a.id WHERE a.x = ?',
        'SELECT * FROM a, b WHERE a.x = ?',
        'SELECT * FROM t WHERE a IN (SELECT x FROM u)',
        'SELECT * FROM t',
        'SELECT * FROM t WHERE a > ?',
      ]) {
        expect(fromSql(sql), isNull, reason: sql);
      }
    });
  });

  group('forAutomaticIndex', () {
    test('reads the columns from the plan', () {
      expect(
        IndexSuggestion.forAutomaticIndex(
          const QueryIssue(
            kind: IssueKind.automaticIndex,
            table: 'b',
            detail:
                'SEARCH b USING AUTOMATIC PARTIAL COVERING INDEX '
                '(label=? AND kind>?)',
          ),
        )?.toString(),
        'CREATE INDEX b_label_kind ON b (label, kind);',
      );
    });

    test('other kinds give nothing', () {
      expect(
        IndexSuggestion.forAutomaticIndex(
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

  test('forReport ignores a candidate for a table without the issue', () {
    const report = QueryReport(
      sql: 'SELECT * FROM "a" WHERE "x" = ?',
      plan: [],
      issues: [
        QueryIssue(kind: IssueKind.fullScan, table: 'b', detail: 'SCAN b'),
      ],
    );
    expect(IndexSuggestion.forReport(report), isEmpty);
  });

  test('toJson round-trips', () {
    const s = IndexSuggestion(table: 't', columns: ['a', 'b'], candidate: true);
    expect(IndexSuggestion.fromJson(s.toJson()), s);
    expect(s.toJson()['sql'], 'CREATE INDEX t_a_b ON t (a, b);');
  });

  test('names that need it are quoted', () {
    const s = IndexSuggestion(
      table: 'order',
      columns: ['group', 'due date'],
      candidate: true,
    );
    expect(s.name, 'order_group_due_date');
    expect(
      s.sql,
      'CREATE INDEX order_group_due_date ON "order" ("group", "due date");',
    );
  });

  group('low-value candidates', () {
    test('numbers and BETWEEN ranges are not boolean columns', () {
      final s = IndexSuggestion.fromSql(
        'SELECT * FROM "tasks" WHERE "owner" = ? AND "due" BETWEEN 0 AND 10',
      )!;
      expect(s.lowValue, isNull);
      expect(s.columns.first, 'owner');
    });

    test('a column compared to 0, 1, TRUE or FALSE', () {
      for (final v in ['0', '1', 'TRUE', 'false']) {
        final s = IndexSuggestion.fromSql(
          'SELECT * FROM "tasks" WHERE "done" = $v ORDER BY "due"',
        )!;
        expect(s.columns, ['done', 'due']);
        expect(s.lowValue, 'boolean column done');
      }
    });

    test('a bare boolean is marked and left out of the columns', () {
      final s = IndexSuggestion.fromSql(
        'SELECT * FROM "tasks" WHERE NOT "done" AND "owner" = ?',
      )!;
      expect(s.columns, ['owner']);
      expect(s.lowValue, 'boolean column done');
      expect(
        s.toString(),
        'CREATE INDEX tasks_owner ON tasks (owner); -- candidate, '
        'low value: boolean column done',
      );
      expect(IndexSuggestion.fromJson(s.toJson()).lowValue, s.lowValue);
    });

    test('an ordinary candidate is not low value', () {
      expect(
        IndexSuggestion.fromSql('SELECT * FROM t WHERE a = ?')!.lowValue,
        isNull,
      );
    });
  });

  group('suggestions in a report', () {
    SchemaTable table(String name, List<(String, String, int)> columns) =>
        SchemaTable(
          name: name,
          columns: [
            for (final (n, type, pk) in columns)
              SchemaColumn(
                name: n,
                type: type,
                notNull: false,
                primaryKey: pk,
                boolean: type == 'BOOLEAN',
              ),
          ],
          indexes: const [],
          foreignKeys: const [],
        );
    final schema = SchemaMap([
      table('steps', [
        ('id', 'INTEGER', 1),
        ('recipe_id', 'INTEGER', 0),
        ('created_at', 'INTEGER', 0),
        ('archived', 'BOOLEAN', 0),
      ]),
      table('kinds', [('id', 'INTEGER', 1), ('label', 'TEXT', 0)]),
      table('lookup', [('id', 'INTEGER', 1), ('code', 'TEXT', 0)]),
    ]);
    QueryReport scan(String sql, String table, {String? callSite}) =>
        QueryReport(
          sql: sql,
          plan: [PlanRow(id: 2, parent: 0, detail: 'SCAN $table')],
          issues: [
            QueryIssue(
              kind: IssueKind.fullScan,
              table: table,
              detail: 'SCAN $table',
            ),
          ],
          tables: [table],
          callSite: callSite,
        );

    test('ranked firm, candidate, then low value; prefixes merged', () {
      final report = QueryDoctorReport(
        schema: schema,
        reports: [
          scan('SELECT * FROM kinds WHERE label = ?', 'kinds'),
          scan('SELECT * FROM steps WHERE archived = ?', 'steps'),
          scan('SELECT * FROM steps WHERE recipe_id = ?', 'steps'),
          scan(
            'SELECT * FROM steps WHERE recipe_id = ? ORDER BY created_at',
            'steps',
          ),
        ],
      );
      expect(report.suggestedIndexes.map((s) => s.toString()), [
        // (recipe_id) starts (recipe_id, created_at): one composite index.
        'CREATE INDEX steps_recipe_id_created_at ON steps '
            '(recipe_id, created_at); -- candidate',
        'CREATE INDEX kinds_label ON kinds (label); -- candidate, '
            'low value: only column of a tiny table',
        'CREATE INDEX steps_archived ON steps (archived); -- candidate, '
            'low value: boolean column archived',
      ]);
    });

    test('nothing for allowTables or issues only test code has', () {
      final report = QueryDoctorReport(
        schema: schema,
        allowTables: const {'lookup'},
        reports: [
          scan('SELECT * FROM lookup WHERE code = ?', 'lookup'),
          scan(
            'SELECT * FROM steps WHERE recipe_id = ?',
            'steps',
            callSite: 'main (test/steps_test.dart 3:1)',
          ),
        ],
      );
      expect(report.suggestedIndexes, isEmpty);
    });

    test('one index per statement: the automatic one wins', () {
      final report = QueryReport(
        sql: 'SELECT * FROM steps WHERE recipe_id = ?',
        plan: const [],
        issues: const [
          QueryIssue(kind: IssueKind.fullScan, table: 'steps', detail: ''),
          QueryIssue(
            kind: IssueKind.automaticIndex,
            table: 'steps',
            detail: 'SEARCH steps USING AUTOMATIC COVERING INDEX (kind=?)',
          ),
        ],
      );
      expect(IndexSuggestion.forReport(report).map((s) => s.toString()), [
        'CREATE INDEX steps_kind ON steps (kind);',
      ]);
    });
  });
}
