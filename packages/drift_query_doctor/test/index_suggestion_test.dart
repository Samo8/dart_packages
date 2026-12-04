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
}
