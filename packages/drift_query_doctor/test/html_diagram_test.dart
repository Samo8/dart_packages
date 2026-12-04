import 'dart:convert';

import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor/src/html/html_diagram.dart';
import 'package:drift_query_doctor/src/html/schema_layout.dart';
import 'package:test/test.dart';

import 'support/schema_fixture.dart';

/// The JSON the page draws from.
Map<String, Object?> data(String html) {
  final m = RegExp(
    r'<script type="application/json" id="data">(.*?)</script>',
    dotAll: true,
  ).firstMatch(html)!;
  return jsonDecode(m.group(1)!) as Map<String, Object?>;
}

QueryReport _stmt(
  String sql, {
  List<QueryIssue> issues = const [],
  List<String> tables = const [],
  String? callSite,
}) => QueryReport(
  sql: sql,
  plan: [for (final t in tables) PlanRow(id: 2, parent: 0, detail: 'SCAN $t')],
  issues: issues,
  tables: tables,
  callSite: callSite,
);

final _report = QueryDoctorReport(
  schema: hubSchema,
  links: hubLinks,
  reports: [
    _stmt(
      'SELECT * FROM steps WHERE recipe_id = ?',
      tables: ['steps'],
      issues: const [
        QueryIssue(
          kind: IssueKind.fullScan,
          table: 'steps',
          detail: 'SCAN steps',
        ),
      ],
      callSite: 'StepsDao.forRecipe (package:app/data/steps_dao.dart 12:5)',
    ),
    _stmt(
      'SELECT * FROM recipes WHERE id = ?',
      tables: ['recipes'],
      callSite: 'RecipesDao.byId (package:app/data/recipes_dao.dart 8:3)',
    ),
    _stmt(
      "SELECT * FROM reviews WHERE body = '</script><!--'",
      tables: ['reviews'],
      issues: const [
        QueryIssue(kind: IssueKind.fullScan, table: 'reviews', detail: 'x'),
      ],
      callSite: 'main (test/reviews_test.dart 4:1)',
    ),
  ],
);

void main() {
  final schemaHtml = hubSchema.toHtml(links: hubLinks);
  final reportHtml = _report.toHtml();

  for (final (name, html) in [('schema', schemaHtml), ('report', reportHtml)]) {
    group('$name page', () {
      test('is self-contained: no http(s) URLs, no external files', () {
        expect(html, isNot(matches(RegExp('https?://', caseSensitive: false))));
        expect(html, isNot(contains('<script src')));
        expect(html, isNot(contains('<link')));
        expect(html, isNot(contains('@import')));
        expect(html, isNot(contains('url(')));
        expect(html, startsWith('<!DOCTYPE html>'));
      });

      test('has every control', () {
        for (final id in [
          'zoom-in',
          'zoom-out',
          'zoom-fit',
          'zoom-100',
          'search',
          'save-svg',
          'theme',
        ]) {
          expect(html, contains('id="$id"'));
        }
        expect(html, contains('prefers-color-scheme: dark'));
      });

      test('cards sit where SchemaLayout puts them', () {
        final layout = SchemaLayout.of(hubSchema, links: hubLinks);
        final tables = (data(html)['tables']! as List).cast<Map>();
        expect(tables, hasLength(hubSchema.tables.length));
        for (final t in tables) {
          final box = layout.cards[t['name']]!;
          expect(
            [t['x'], t['y'], t['w'], t['h']],
            [box.x, box.y, box.w, box.h],
          );
        }
        final recipes = tables.firstWhere((t) => t['name'] == 'recipes');
        final status = (recipes['rows'] as List).cast<Map>().firstWhere(
          (r) => r['name'] == 'status',
        );
        expect(status['badges'], ['IDX']);
        expect(status['indexes'], ['recipes_status']);
        expect(data(html)['joins'], hasLength(5));
      });
    });
  }

  test('a schema page has no statements', () {
    expect(data(schemaHtml)['mode'], 'schema');
    expect(data(schemaHtml)['statements'], isEmpty);
  });

  test('a report page carries every statement with its file and kind', () {
    final d = data(reportHtml);
    expect(d['mode'], 'report');
    final statements = (d['statements']! as List).cast<Map>();
    expect(statements.map((s) => s['status']), ['new', 'new', 'clean']);

    final steps = statements.first;
    expect(steps['file'], 'package:app/data/steps_dao.dart');
    expect(steps['test'], isFalse);
    expect(steps['tables'], ['steps']);
    expect(steps['issues'], [
      {'kind': 'fullScan', 'table': 'steps', 'detail': 'SCAN steps'},
    ]);
    expect((steps['suggestions'] as List).single, {
      'table': 'steps',
      'columns': ['recipe_id'],
      'sql': 'CREATE INDEX steps_recipe_id ON steps (recipe_id);',
      'candidate': true,
    });

    final reviews = statements[1];
    expect(reviews['test'], isTrue);
    expect(reviews['file'], 'test/reviews_test.dart');

    final clean = statements.last;
    expect(clean['issues'], isEmpty);
    expect(clean['suggestions'], isEmpty);
  });

  test('SQL cannot end the data block early', () {
    final block = RegExp(
      r'id="data">(.*?)</script>',
      dotAll: true,
    ).firstMatch(reportHtml)!.group(1)!;
    expect(block, isNot(contains('<')));
    expect(reportHtml, contains("body = '\\u003c/script>\\u003c!--'"));
  });

  test('shortFile and isTestFile', () {
    expect(shortFile('package:app/a.dart'), 'package:app/a.dart');
    expect(shortFile('file:///home/me/app/lib/src/a.dart'), 'lib/src/a.dart');
    expect(shortFile('test/a_test.dart'), 'test/a_test.dart');
    expect(shortFile('/x/y/z.dart'), 'z.dart');
    expect(isTestFile('test/a_test.dart'), isTrue);
    expect(isTestFile('integration_test/app_test.dart'), isTrue);
    expect(isTestFile('lib/src/a.dart'), isFalse);
  });

  test('the script parses', () {
    final js = RegExp(
      r'<script>\n(.*?)</script>',
      dotAll: true,
    ).firstMatch(reportHtml)!.group(1)!;
    expect(js, contains("'use strict'"));
    // Balanced, as a cheap guard against a broken edit; a browser run is
    // the real check.
    for (final (open, close) in [('(', ')'), ('{', '}'), ('[', ']')]) {
      expect(open.allMatches(js).length, close.allMatches(js).length);
    }
  });
}
