// Records EXPLAIN QUERY PLAN output from real sqlite into
// test/fixtures/plans.json, so PlanAnalyzer tests need no database.
//
// Run from the package root after adding a case:
//   dart run tool/record_plans.dart
import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

const _schema = [
  'CREATE TABLE a (id INTEGER PRIMARY KEY, cat TEXT, name TEXT)',
  'CREATE INDEX a_cat ON a (cat)',
  'CREATE TABLE b (id INTEGER PRIMARY KEY, a_id INTEGER, label TEXT)',
  'CREATE TABLE lookup (code TEXT PRIMARY KEY, label TEXT) WITHOUT ROWID',
];

const _cases = <String, String>{
  'select_all': 'SELECT * FROM a',
  'by_rowid': 'SELECT * FROM a WHERE id = ?',
  'by_indexed_column': 'SELECT * FROM a WHERE cat = ?',
  'by_unindexed_column': 'SELECT * FROM a WHERE name = ?',
  'order_by_unindexed': 'SELECT * FROM a ORDER BY name',
  'order_by_indexed': 'SELECT * FROM a ORDER BY cat',
  'covering_index': 'SELECT cat FROM a',
  'group_by_unindexed': 'SELECT name, COUNT(*) FROM a GROUP BY name',
  'distinct_unindexed': 'SELECT DISTINCT name FROM a',
  'join_unindexed': 'SELECT * FROM b JOIN a ON a.id = b.a_id',
  'join_automatic_index': 'SELECT * FROM a JOIN b ON b.label = a.name',
  'plain_alias': 'SELECT * FROM a AS x WHERE x.name = ?',
  'in_subquery': 'SELECT * FROM a WHERE name IN (SELECT label FROM b)',
  'from_subquery':
      'SELECT * FROM (SELECT name, COUNT(*) AS n FROM a GROUP BY name) s '
      'WHERE s.n > ?',
  'update_unindexed': 'UPDATE a SET cat = ? WHERE name = ?',
  'delete_unindexed': 'DELETE FROM b WHERE a_id = ?',
  'drift_alias':
      'SELECT "t0"."id" FROM "a" "t0" INNER JOIN "b" "t1" '
      'ON "t1"."a_id" = "t0"."id" WHERE "t0"."cat" = ?',
  'cte':
      'WITH x AS MATERIALIZED (SELECT cat FROM a WHERE cat = ?) '
      'SELECT * FROM x',
  'subquery':
      'SELECT * FROM (SELECT name FROM a WHERE id = ? '
      'UNION ALL SELECT label FROM b WHERE id = ?)',
  'constant_row': 'SELECT 1',
  'without_rowid_lookup': 'SELECT * FROM lookup WHERE code = ?',
  'sqlite_master': "SELECT name FROM sqlite_master WHERE type = 'index'",
  'doctor_table_lookup':
      "SELECT name FROM sqlite_schema WHERE type = 'table' "
      "UNION SELECT name FROM sqlite_temp_schema WHERE type = 'table'",
  'pragma_sorted': 'SELECT * FROM pragma_table_info(?) ORDER BY name',
};

void main() {
  final db = sqlite3.openInMemory();
  try {
    _schema.forEach(db.execute);
    final version = db.select('SELECT sqlite_version() AS v').first['v'];
    final out = [
      for (final MapEntry(key: name, value: sql) in _cases.entries)
        {
          'name': name,
          'sql': sql,
          'sqlite_version': version,
          'rows': [
            for (final r in db.select(
              'EXPLAIN QUERY PLAN $sql',
              List.filled('?'.allMatches(sql).length, 1),
            ))
              {'id': r['id'], 'parent': r['parent'], 'detail': r['detail']},
          ],
        },
    ];
    final file = File('test/fixtures/plans.json')..createSync(recursive: true);
    file.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(out)}\n',
    );
    stdout.writeln(
      'Wrote ${out.length} plans (sqlite $version) to ${file.path}',
    );
  } finally {
    db.close();
  }
}
