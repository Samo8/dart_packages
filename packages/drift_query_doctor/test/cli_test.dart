import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:drift_query_doctor/collector.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor/src/cli/cli.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import 'support/test_db.dart';

QueryReport _report(String sql, String table) => QueryReport(
  sql: sql,
  callSite: 'main (test.dart 1:1)',
  plan: [PlanRow(id: 2, parent: 0, detail: 'SCAN $table')],
  issues: [
    QueryIssue(kind: IssueKind.fullScan, table: table, detail: 'SCAN $table'),
  ],
);

const _scanItems = 'SELECT * FROM "items" WHERE "title" = ?';
const _scanTags = 'SELECT * FROM "tags" WHERE "label" = ?';

/// Runs the CLI and keeps what it printed.
Future<({int code, String out, String err})> cli(List<String> args) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await runCli(args, out: out, err: err);
  return (code: code, out: out.toString(), err: err.toString());
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory tmp;
  late String reports;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('query_doctor_cli_');
    reports = '${tmp.path}/reports';
    final collector = QueryReportCollector(reports)
      ..add(_report(_scanItems, 'items'))
      ..add(_report(_scanItems, 'items'));
    final db = TestDb(NativeDatabase.memory());
    await collector.addSchema(db);
    await db.close();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('report', () {
    test('prints Markdown by default and exits 0 without --fail', () async {
      final r = await cli(['report', reports]);
      expect(r.code, 0);
      expect(r.out, startsWith('# Query doctor report'));
      expect(r.out, contains('1 statement with new issues, touching 1 of 3'));
      expect(r.out, contains('CREATE INDEX items_title ON items (title);'));
      expect(r.err, contains('1 new statement with issues.'));
    });

    test('-f html, or --out *.html, writes the report page', () async {
      final r = await cli(['report', reports, '-f', 'html']);
      expect(r.code, 0);
      expect(r.out, startsWith('<!DOCTYPE html>'));
      expect(r.out, contains('"mode":"report"'));
      expect(r.out, isNot(matches(RegExp('https?://'))));

      final out = '${tmp.path}/report.html';
      expect((await cli(['report', reports, '-o', out])).code, 0);
      expect(File(out).readAsStringSync(), contains('Code &rarr; tables'));
    });

    test(
      'test call sites do not fail the run unless --include-tests',
      () async {
        final dir = '${tmp.path}/tests_only';
        QueryReportCollector(dir).add(
          QueryReport(
            sql: _scanItems,
            plan: const [PlanRow(id: 2, parent: 0, detail: 'SCAN items')],
            issues: const [
              QueryIssue(kind: IssueKind.fullScan, table: 'items', detail: ''),
            ],
            callSite: 'main (test/items_test.dart 4:2)',
          ),
        );
        final appOnly = await cli(['report', dir, '--fail']);
        expect(appOnly.code, 0);
        expect(
          appOnly.err,
          contains('1 more from test code only (not counted)'),
        );
        expect(appOnly.out, contains('## From test code only (not counted)'));

        final all = await cli(['report', dir, '--fail', '--include-tests']);
        expect(all.code, 1);
      },
    );

    test('--format json is versioned and has a summary', () async {
      final r = await cli(['report', reports, '--format', 'json']);
      final json = jsonDecode(r.out) as Map<String, Object?>;
      expect(json['version'], 1);
      expect(json['summary'], {
        'newStatements': 1,
        'knownStatements': 0,
        'cleanStatements': 0,
        'insertStatements': 0,
        'testStatements': 0,
        'newIssuesByKind': {'fullScan': 1, 'tempBTree': 0, 'automaticIndex': 0},
        'tablesWithNewIssues': ['items'],
        'suggestedIndexes': 1,
        'tables': 3,
        'tablesNotChecked': ['statuses', 'tags'],
        'tablesOnlyWritten': <String>[],
      });
      expect(json.keys, [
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

    test('--out picks the format from the extension', () async {
      final md = '${tmp.path}/out/QUERY_DOCTOR.md';
      final json = '${tmp.path}/out/report.json';
      expect((await cli(['report', reports, '-o', md])).code, 0);
      expect((await cli(['report', reports, '-o', json])).code, 0);
      expect(File(md).readAsStringSync(), startsWith('# Query doctor'));
      expect(jsonDecode(File(json).readAsStringSync()), isA<Map>());
    });

    test('--fail exits 1 on issues', () async {
      final r = await cli(['report', reports, '--fail']);
      expect(r.code, ExitCode.issues);
      expect(r.err, contains('Failing'));
    });

    test(
      'baseline: accept current issues, then fail only on new ones',
      () async {
        final baseline = '${tmp.path}/baseline.json';
        final update = await cli([
          'report',
          reports,
          '--baseline',
          baseline,
          '--update-baseline',
        ]);
        expect(update.code, 0);
        expect(jsonDecode(File(baseline).readAsStringSync()), {
          'version': 1,
          'accepted': [
            {'sql': _scanItems, 'kind': 'fullScan', 'table': 'items'},
          ],
        });

        final clean = await cli(['report', reports, '-b', baseline, '--fail']);
        expect(clean.code, 0);
        expect(clean.out, contains('No new issues, 1 known statement'));
        expect(clean.out, contains('## Known issues (baseline)'));

        QueryReportCollector(reports).add(_report(_scanTags, 'tags'));
        final dirty = await cli(['report', reports, '-b', baseline, '--fail']);
        expect(dirty.code, ExitCode.issues);
        expect(dirty.out, contains('### `tags`'));
        expect(dirty.out, isNot(contains('### `items`')));
      },
    );

    test('--checks and --allow-tables filter what is reported', () async {
      final allowed = await cli([
        'report',
        reports,
        '--allow-tables',
        'items',
        '--fail',
      ]);
      expect(allowed.code, 0);
      final sortsOnly = await cli([
        'report',
        reports,
        '--checks',
        'tempBTree',
        '--fail',
      ]);
      expect(sortsOnly.code, 0);
    });

    test('--allow-tables drops a sort on the table it belongs to', () async {
      QueryReportCollector(reports).add(
        const QueryReport(
          sql: 'SELECT * FROM "items" ORDER BY "title"',
          plan: [
            PlanRow(id: 3, parent: 0, detail: 'USE TEMP B-TREE FOR ORDER BY'),
          ],
          issues: [
            QueryIssue(
              kind: IssueKind.tempBTree,
              table: null,
              detail: 'USE TEMP B-TREE FOR ORDER BY',
            ),
          ],
          tables: ['items'],
        ),
      );
      final r = await cli([
        'report',
        reports,
        '--allow-tables',
        'items',
        '--fail',
      ]);
      expect(r.code, 0);
    });

    test('--link draws a convention join', () async {
      final r = await cli([
        'report',
        reports,
        '--link',
        'statuses.code=items.category',
      ]);
      expect(r.out, contains('statuses }o..|| items'));
    });

    test('errors: usage 64, bad data 65, missing input 66', () async {
      expect((await cli(['report'])).code, ExitCode.usage);
      expect((await cli(['report', reports, 'extra'])).code, ExitCode.usage);
      expect(
        (await cli(['report', reports, '--checks', 'nope'])).code,
        ExitCode.usage,
      );
      expect(
        (await cli(['report', reports, '--update-baseline'])).code,
        ExitCode.usage,
      );
      expect(
        (await cli(['report', '${tmp.path}/nope'])).code,
        ExitCode.noInput,
      );
      expect(
        (await cli(['report', reports, '-b', '${tmp.path}/nope'])).code,
        ExitCode.noInput,
      );
      File('${tmp.path}/bad.json').writeAsStringSync('{"version": 99}');
      expect(
        (await cli(['report', reports, '-b', '${tmp.path}/bad.json'])).code,
        ExitCode.data,
      );
      expect((await cli(['nope'])).code, ExitCode.usage);
    });

    test('a bad --link exits 65 in every format', () async {
      for (final format in ['markdown', 'json', 'html']) {
        for (final link in ['nope.x=items.id', 'items.id', 'a=b=c']) {
          final r = await cli([
            'report',
            reports,
            '-f',
            format,
            '--link',
            link,
          ]);
          expect(r.code, ExitCode.data, reason: '$format $link');
          expect(r.err, contains('Bad --link'));
        }
      }
    });

    test('unreadable report or schema files exit 65', () async {
      final reportFile = Directory(
        reports,
      ).listSync().whereType<File>().firstWhere((f) => f.path.endsWith('l'));
      reportFile.writeAsStringSync('{"sql": tru', mode: FileMode.append);
      var r = await cli(['report', reports]);
      expect(r.code, ExitCode.data);
      expect(r.err, contains('Bad file'));

      reportFile.writeAsStringSync('');
      Directory(reports)
          .listSync()
          .whereType<File>()
          .firstWhere((f) => f.path.endsWith('.json'))
          .writeAsStringSync('[]');
      r = await cli(['report', reports]);
      expect(r.code, ExitCode.data);
    });

    test('an output that cannot be written exits 73', () async {
      final file = File('${tmp.path}/a-file')..writeAsStringSync('');
      final out = await cli(['report', reports, '-o', '${file.path}/r.md']);
      expect(out.code, ExitCode.cantCreate);
      expect(out.err, contains('Could not write'));
      final baseline = await cli([
        'report',
        reports,
        '-b',
        '${file.path}/b.json',
        '--update-baseline',
      ]);
      expect(baseline.code, ExitCode.cantCreate);
    });
  });

  group('schema and explain on a sqlite file', () {
    late String dbFile;
    setUp(() {
      dbFile = '${tmp.path}/app.db';
      sqlite3.open(dbFile)
        ..execute('''
          CREATE TABLE recipes (id INTEGER PRIMARY KEY, cuisine TEXT);
          CREATE INDEX recipes_cuisine ON recipes (cuisine);
          CREATE TABLE steps (id INTEGER PRIMARY KEY, recipe_id INTEGER,
            created INTEGER);
        ''')
        ..close();
    });

    test('schema prints Mermaid, Markdown or JSON', () async {
      final mermaid = await cli([
        'schema',
        dbFile,
        '--link',
        'steps.recipe_id=recipes.id',
      ]);
      expect(mermaid.code, 0);
      expect(mermaid.out, startsWith('erDiagram\n'));
      expect(mermaid.out, contains('    TEXT cuisine\n'));
      expect(mermaid.out, contains('steps }o..|| recipes'));

      final md = await cli(['schema', dbFile, '-f', 'markdown']);
      expect(md.out, contains('```mermaid\nerDiagram'));

      final json = await cli(['schema', dbFile, '-f', 'json']);
      final tables = (jsonDecode(json.out) as Map)['tables'] as List;
      expect(tables.map((t) => (t as Map)['name']), ['recipes', 'steps']);
    });

    test('schema -f html, or --out *.html, writes one offline page', () async {
      final r = await cli(['schema', dbFile, '-f', 'html']);
      expect(r.code, 0);
      expect(r.out, startsWith('<!DOCTYPE html>'));
      expect(r.out, contains('<title>Schema of app.db</title>'));
      expect(r.out, isNot(matches(RegExp('https?://'))));

      final out = '${tmp.path}/schema.html';
      expect((await cli(['schema', dbFile, '-o', out])).code, 0);
      expect(File(out).readAsStringSync(), startsWith('<!DOCTYPE html>'));
    });

    group('explain --with-index', () {
      const sql = 'SELECT * FROM steps WHERE recipe_id = ?';
      const index = 'CREATE INDEX steps_recipe_id ON steps (recipe_id)';

      test('shows the plan before and after, side by side', () async {
        final r = await cli([
          'explain',
          dbFile,
          sql,
          '--with-index',
          index,
          '--fail',
        ]);
        expect(r.code, 0);
        final lines = r.out.split('\n');
        expect(lines.first, matches(RegExp(r'^Before +After \(with 1 new')));
        expect(r.out, contains('SCAN steps'));
        expect(
          r.out,
          contains('SEARCH steps USING INDEX steps_recipe_id (recipe_id=?)'),
        );
        expect(
          lines.firstWhere((l) => l.startsWith('Issue')),
          matches(RegExp(r'^Issue: fullScan on steps +OK: no issues$')),
        );
        // The file itself is untouched.
        final db = sqlite3.open(dbFile);
        addTearDown(db.close);
        expect(
          db.select("SELECT name FROM sqlite_master WHERE type = 'index'"),
          hasLength(1),
        );
      });

      test('--fail when the plan still has issues after', () async {
        final r = await cli([
          'explain',
          dbFile,
          sql,
          '--with-index',
          'CREATE INDEX steps_created ON steps (created)',
          '--fail',
        ]);
        expect(r.code, 1);
        expect(r.out, contains('Still suggested: CREATE INDEX'));
      });

      test('-f json has before and after', () async {
        final r = await cli([
          'explain',
          dbFile,
          sql,
          '--with-index',
          index,
          '-f',
          'json',
        ]);
        final json = jsonDecode(r.out) as Map<String, Object?>;
        expect(json.keys, ['version', 'sql', 'withIndex', 'before', 'after']);
        final before = json['before']! as Map<String, Object?>;
        final after = json['after']! as Map<String, Object?>;
        expect(before['issues'], hasLength(1));
        expect(before['suggestedIndexes'], hasLength(1));
        expect(after['issues'], isEmpty);
        expect(json['withIndex'], [index]);
      });

      test('works with FTS5 tables in the schema', () async {
        sqlite3.open(dbFile)
          ..execute('CREATE VIRTUAL TABLE search USING fts5(body)')
          ..close();
        final r = await cli(['explain', dbFile, sql, '--with-index', index]);
        expect(r.code, 0, reason: r.err);
        expect(r.out, contains('USING INDEX steps_recipe_id'));
      });

      test('a bad statement is a data error', () async {
        final r = await cli([
          'explain',
          dbFile,
          sql,
          '--with-index',
          'CREATE INDEX x ON nope (a)',
        ]);
        expect(r.code, 65);
        expect(r.err, contains('--with-index'));
      });
    });

    test('explain: an indexed lookup is OK', () async {
      final r = await cli([
        'explain',
        dbFile,
        'SELECT * FROM recipes WHERE cuisine = ?',
        '--fail',
      ]);
      expect(r.code, 0);
      expect(r.out, contains('OK: no issues.'));
      expect(
        r.out,
        contains('SEARCH recipes USING COVERING INDEX recipes_cuisine'),
      );
    });

    test('explain: a scan fails with --fail and suggests an index', () async {
      const sql = 'SELECT * FROM steps WHERE recipe_id = ? ORDER BY created';
      final text = await cli(['explain', dbFile, sql, '--fail']);
      expect(text.code, ExitCode.issues);
      expect(text.out, contains('fullScan on steps'));
      expect(
        text.out,
        contains(
          'CREATE INDEX steps_recipe_id_created '
          'ON steps (recipe_id, created); -- candidate',
        ),
      );

      final json = await cli(['explain', dbFile, sql, '-f', 'json']);
      final map = jsonDecode(json.out) as Map<String, Object?>;
      expect(map['version'], 1);
      expect((map['issues']! as List).map((i) => (i as Map)['kind']), [
        'fullScan',
        'tempBTree',
      ]);
      expect(map['suggestedIndexes'], hasLength(1));
    });

    test('explain: bad SQL exits 65, missing file 66', () async {
      expect(
        (await cli(['explain', dbFile, 'SELEC nope'])).code,
        ExitCode.data,
      );
      final two = await cli([
        'explain',
        dbFile,
        'SELECT * FROM recipes; SELECT * FROM steps',
      ]);
      expect(two.code, ExitCode.data);
      expect(two.err, contains('one statement'));
      expect(
        (await cli(['explain', dbFile, 'SELECT * FROM recipes;'])).code,
        0,
      );
      expect(
        (await cli(['explain', '${tmp.path}/x.db', 'SELECT 1'])).code,
        ExitCode.noInput,
      );
      expect(
        (await cli(['schema', '${tmp.path}/x.db'])).code,
        ExitCode.noInput,
      );
    });
  });
}
