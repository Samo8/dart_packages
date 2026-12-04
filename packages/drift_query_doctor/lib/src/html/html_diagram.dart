import 'dart:convert';

import '../index_suggestion.dart';
import '../query_doctor.dart';
import '../query_doctor_report.dart';
import '../schema_map.dart';
import 'html_assets.dart';
import 'schema_layout.dart';

/// Renders the schema, and with a [report] its issues, as one HTML file that
/// opens from `file://` with no network: CSS, JavaScript and data are inline.
///
/// Card positions come from [SchemaLayout], so the same schema always draws
/// the same way.
String renderHtml({
  required SchemaMap schema,
  Map<String, String> links = const {},
  QueryDoctorReport? report,
  String? title,
}) {
  final layout = SchemaLayout.of(schema, links: links);
  final unjoined = layout.unjoined.toSet();
  final data = <String, Object?>{
    'title': title ?? (report == null ? 'Schema' : 'Query doctor report'),
    'mode': report == null ? 'schema' : 'report',
    'metrics': {
      'headerHeight': SchemaLayout.headerHeight,
      'rowHeight': SchemaLayout.rowHeight,
      'charWidth': SchemaLayout.charWidth,
      'padding': SchemaLayout.padding,
    },
    'tables': [
      for (final t in schema.tables)
        if (layout.cards[t.name] case final box?)
          {
            'name': t.name,
            'x': box.x,
            'y': box.y,
            'w': box.w,
            'h': box.h,
            'unjoined': unjoined.contains(t.name),
            'rows': [
              for (final r in layout.rows[t.name]!)
                {
                  'name': r.name,
                  'type': r.type,
                  'badges': r.badges,
                  'indexes': r.indexes,
                },
            ],
            'indexes': [
              for (final i in t.indexes)
                {
                  'name': i.name,
                  'columns': i.columns,
                  'unique': i.unique,
                  'origin': i.origin,
                },
            ],
          },
    ],
    'joins': [
      for (final j in layout.joins)
        {
          'from': j.fromTable,
          'fromColumn': j.fromColumn,
          'to': j.toTable,
          'toColumn': j.toColumn,
          'declared': j.declared,
        },
    ],
    'label': switch (layout.unjoinedLabel) {
      final l? => {'x': l.x, 'y': l.y},
      null => null,
    },
    'statements': report == null ? const [] : _statements(report),
    'summary': report?.summary,
  };
  return _page(data);
}

List<Map<String, Object?>> _statements(QueryDoctorReport report) {
  Map<String, Object?> entry(QueryReport r, String status) {
    final file = r.callSiteFile;
    final short = file == null ? null : shortFile(file);
    return {
      'sql': r.sql,
      'status': status,
      'issues': [
        for (final i in r.issues)
          {'kind': i.kind.name, 'table': i.table, 'detail': i.detail},
      ],
      'tables': {...r.tables, for (final i in r.issues) ?i.table}.toList()
        ..sort(),
      'callSite': r.callSite,
      'file': short,
      'test': short != null && isTestFile(short),
      'plan': r.planText,
      'suggestions': [
        if (r.issues.isNotEmpty)
          for (final IndexSuggestion s in report.suggestionsFor(r))
            {
              'table': s.table,
              'columns': s.columns,
              'sql': s.sql,
              'candidate': s.candidate,
            },
      ],
    };
  }

  return [
    for (final r in report.newReports) entry(r, 'new'),
    for (final r in report.knownReports) entry(r, 'known'),
    for (final r in report.cleanReports) entry(r, 'clean'),
  ];
}

/// [file] from the project root: `file:///…/app/lib/a.dart` -> `lib/a.dart`.
/// `package:` URIs are kept.
String shortFile(String file) {
  if (file.startsWith('package:')) return file;
  final m = RegExp(
    r'(?:^|/)((?:lib|test|integration_test)/.*)$',
  ).firstMatch(file);
  return m?.group(1) ?? file.split('/').last;
}

/// Whether [file] (as [shortFile] gives it) is a test file.
bool isTestFile(String file) =>
    RegExp(r'(^|/)(test|integration_test)/').hasMatch(file) ||
    file.endsWith('_test.dart');

String _escape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _page(Map<String, Object?> data) {
  // `<` as <, so no `</script>` or `<!--` in the data ends the block.
  final json = jsonEncode(data).replaceAll('<', r'\u003c');
  final title = _escape(data['title']! as String);
  final report = data['mode'] == 'report';
  return '''
<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="generator" content="drift_query_doctor">
<title>$title</title>
<style>
$htmlCss
</style>
</head>
<body class="${report ? 'report' : 'schema'}">
<header class="bar">
  <strong class="title">$title</strong>
  <nav class="tabs" ${report ? '' : 'hidden'}>
    <button data-view="schema" class="on" type="button">Schema</button>
    <button data-view="code" type="button">Code &rarr; tables</button>
  </nav>
  <input id="search" type="search" placeholder="Find a table" list="table-names" aria-label="Find a table">
  <datalist id="table-names"></datalist>
  <label class="toggle" ${report ? '' : 'hidden'}><input id="hide-tests" type="checkbox"> Hide test/ call sites</label>
  <span class="spacer"></span>
  <span class="zoom">
    <button id="zoom-out" type="button" title="Zoom out">&minus;</button>
    <button id="zoom-in" type="button" title="Zoom in">+</button>
    <button id="zoom-fit" type="button" title="Fit to screen">Fit</button>
    <button id="zoom-100" type="button" title="Actual size">100%</button>
  </span>
  <button id="save-svg" type="button" title="Save the drawing as SVG">Save SVG</button>
  <button id="theme" type="button" title="Light or dark">Theme</button>
</header>
<div id="legend" class="legend" ${report ? '' : 'hidden'}>
  <span><i class="k-fullScan"></i>full scan</span>
  <span><i class="k-tempBTree"></i>temp B-tree sort</span>
  <span><i class="k-automaticIndex"></i>automatic index</span>
  <span><i class="k-clean"></i>clean</span>
  <span id="counts"></span>
</div>
<main>
  <svg id="schema-view" class="view"><g class="viewport"></g></svg>
  <svg id="code-view" class="view" hidden><g class="viewport"></g></svg>
  <aside id="panel" hidden><button id="panel-close" type="button" title="Close">&times;</button><div id="panel-body"></div></aside>
  <div id="tip" hidden></div>
</main>
<script type="application/json" id="data">$json</script>
<script>
$htmlJs
</script>
</body>
</html>
''';
}
