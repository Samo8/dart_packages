import 'dart:convert';

import '../call_site.dart';
import '../index_suggestion.dart';
import '../plan_analyzer.dart';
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
    'streamLabel': QueryReport.streamLabel,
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
    'statements': report == null ? const [] : _statements(report),
    'includeTests': report?.includeTests ?? false,
    'summary': report?.summary,
  };
  return _page(data);
}

List<Map<String, Object?>> _statements(QueryDoctorReport counted) {
  // Every statement, test ones too: the page's toggle decides what counts.
  final report = QueryDoctorReport(
    schema: counted.schema,
    reports: counted.reports,
    links: counted.links,
    baseline: counted.baseline,
    includeTests: true,
    allowTables: counted.allowTables,
  );
  // One entry per statement: an issue the baseline accepts is marked
  // known, and only new ones colour tables.
  Map<String, Object?> entry(QueryReport r) {
    final file = r.callSiteFile;
    final short = file == null ? null : shortFile(file);
    final baseline = report.baseline;
    bool known(QueryIssue i) => baseline?.accepts(r.sql, i) ?? false;
    return {
      'sql': r.sql,
      'status': r.issues.isEmpty
          ? 'clean'
          : r.issues.every(known)
          ? 'known'
          : 'new',
      'issues': [
        for (final i in r.issues)
          // Resolved as the report counts it, so the page agrees with it.
          {
            'kind': i.kind.name,
            'table': r.tableOf(i),
            'detail': i.detail,
            'known': known(i),
          },
      ],
      'tables': {...r.tables, for (final i in r.issues) ?r.tableOf(i)}.toList()
        ..sort(),
      'callSite': r.callSite,
      'stream': r.isStream,
      'file': short,
      'test': r.isTestCallSite,
      'write': r.isWrite,
      'checked': r.isChecked,
      'plan': r.planText,
      'suggestions': [
        if (r.issues.isNotEmpty)
          for (final IndexSuggestion s in report.suggestionsFor(r))
            {
              'table': s.table,
              'columns': s.columns,
              'sql': s.sql,
              'candidate': s.candidate,
              'lowValue': s.lowValue,
            },
      ],
    };
  }

  final entries = [for (final r in report.countedReports) entry(r)];
  const order = {'new': 0, 'known': 1, 'clean': 2};
  return entries..sort((a, b) => order[a['status']]! - order[b['status']]!);
}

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
  <label class="toggle" ${report ? '' : 'hidden'} title="Statements run from test code are listed but, by default, do not colour tables or count."><input id="include-tests" type="checkbox"> Include test/ call sites</label>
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
<details id="legend" class="legend">
  <summary>Key<span class="r-only"> <i class="sw k-fullScan"></i>full scan <i class="sw k-tempBTree"></i>temp B-tree sort <i class="sw k-automaticIndex"></i>automatic index <i class="sw k-clean"></i>clean <span id="counts"></span></span></summary>
  <ul>
    <li class="r-only"><i class="sw k-fullScan"></i><i class="sw k-tempBTree"></i><i class="sw k-automaticIndex"></i> <b>Border</b>: the worst issue an app statement has on the table: full scan, temp B-tree sort or automatic index.</li>
    <li class="r-only"><i class="sw k-clean"></i> <b>Green border</b>: statements read the table, none with issues.</li>
    <li class="r-only"><i class="sw k-writes"></i> <b>Dashed border</b>: only writes seen; code inserted rows, no statement read it.</li>
    <li class="r-only"><i class="sw k-unchecked"></i> <b>Grey</b>: no checked statement touched the table.</li>
    <li class="r-only"><i class="sw row k-fullScan"></i> <b>Shaded row</b>: a column of a suggested index, in the colour of the issue it would fix.</li>
    <li class="r-only"><span class="tag">test</span> A statement run from test code. It is listed, but colours and counts only with <i>Include test/ call sites</i>.</li>
    <li><span class="bdg b-PK">PK</span> primary key, <span class="bdg b-FK">FK</span> joins another table, <span class="bdg b-IDX">IDX</span> first column of an index; hover a row for index names.</li>
    <li><i class="ln"></i> foreign key, <i class="ln dashed"></i> --link join. The dot marks the child column, the arrow the parent column it refers to.</li>
  </ul>
</details>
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
