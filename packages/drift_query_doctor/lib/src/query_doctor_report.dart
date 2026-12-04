import 'baseline.dart';
import 'html/html_diagram.dart';
import 'index_suggestion.dart';
import 'plan_analyzer.dart';
import 'query_doctor.dart';
import 'schema_map.dart';

/// A report for developers, agents and CI: the schema diagram, issues
/// grouped by table, suggested indexes and, with a [baseline], which issues
/// are new.
///
/// ```dart
/// final report = QueryDoctorReport(
///   schema: await SchemaMap.read(db),
///   reports: doctor.reports,
/// );
/// File('QUERY_DOCTOR.md').writeAsStringSync(report.toMarkdown());
/// ```
class QueryDoctorReport {
  /// A report on [reports] against [schema].
  const QueryDoctorReport({
    required this.schema,
    required this.reports,
    this.links = const {},
    this.baseline,
  });

  /// The version of the [toJson] shape. It changes only when a field is
  /// removed or changes meaning; new fields can appear at any time.
  static const formatVersion = 1;

  /// The schema to draw; empty to leave the diagram out.
  final SchemaMap schema;

  /// Every recorded statement: with issues (new and known) and, when
  /// recorded with `recordAll`, clean ones.
  final List<QueryReport> reports;

  /// Statements without issues, as recorded with `recordAll`.
  List<QueryReport> get cleanReports => [
    for (final r in reports)
      if (r.issues.isEmpty) r,
  ];

  /// Convention joins to draw in the diagram; see [SchemaMap.toMermaid].
  final Map<String, String> links;

  /// Issues accepted earlier. Without one, every issue is new.
  final Baseline? baseline;

  /// Statements with issues the [baseline] does not accept, holding only
  /// those issues.
  List<QueryReport> get newReports => _split(accepted: false);

  /// Statements with issues the [baseline] accepts, holding only those.
  List<QueryReport> get knownReports => _split(accepted: true);

  /// Whether any issue is not in the [baseline]: what a CI gate fails on.
  bool get hasNewIssues => newReports.isNotEmpty;

  List<QueryReport> _split({required bool accepted}) {
    final b = baseline;
    return [
      for (final r in reports)
        ?r.where((i) => (b?.accepts(r.sql, i) ?? false) == accepted),
    ];
  }

  /// Statements in [of] (default: [newReports]), keyed by the tables they
  /// touch. Statements whose only issue is a temp B-tree, which names no
  /// table, are under `null`.
  Map<String?, List<QueryReport>> byTable([List<QueryReport>? of]) {
    final groups = <String?, List<QueryReport>>{};
    for (final r in of ?? newReports) {
      final tables = {for (final i in r.issues) i.table}..remove(null);
      for (final t in tables.isEmpty ? const <String?>[null] : tables) {
        (groups[t] ??= []).add(r);
      }
    }
    return groups;
  }

  /// Indexes that would likely remove the issues in [newReports]: firm ones
  /// from automatic indexes first, then candidates read from `WHERE` /
  /// `ORDER BY`. Columns that an existing index already starts with are left
  /// out.
  List<IndexSuggestion> get suggestedIndexes {
    final all = {for (final r in newReports) ...suggestionsFor(r)}.toList();
    return [
      ...all.where((s) => !s.candidate),
      ...all.where((s) => s.candidate),
    ];
  }

  /// Suggestions for one statement, leaving out ones an existing index
  /// already covers.
  List<IndexSuggestion> suggestionsFor(QueryReport report) {
    final existing = {
      for (final t in schema.tables)
        for (final i in t.indexes) '${t.name}(${i.columns.join(',')}',
    };
    bool covered(IndexSuggestion s) {
      final prefix = '${s.table}(${s.columns.join(',')}';
      return existing.any((e) => e == prefix || e.startsWith('$prefix,'));
    }

    return [
      for (final s in IndexSuggestion.forReport(report))
        if (!covered(s)) s,
    ];
  }

  /// Counts for a quick look, e.g. by a CI step or an agent.
  Map<String, Object?> get summary {
    final news = newReports;
    final newIssues = news.expand((r) => r.issues).toList();
    return {
      'newStatements': news.length,
      'knownStatements': knownReports.length,
      'cleanStatements': cleanReports.length,
      'newIssuesByKind': {
        for (final kind in IssueKind.values)
          kind.name: newIssues.where((i) => i.kind == kind).length,
      },
      'tablesWithNewIssues': byTable(news).keys.whereType<String>().toList()
        ..sort(),
      'suggestedIndexes': suggestedIndexes.length,
      'tables': schema.tables.length,
    };
  }

  /// A stable shape for tools and agents. `version` is [formatVersion].
  Map<String, Object?> toJson() => {
    'version': formatVersion,
    'summary': summary,
    'newIssues': [for (final r in newReports) r.toJson()],
    'knownIssues': [for (final r in knownReports) r.toJson()],
    'cleanStatements': [
      for (final r in cleanReports)
        {'sql': r.sql, 'callSite': r.callSite, 'tables': r.tables},
    ],
    'suggestedIndexes': [for (final s in suggestedIndexes) s.toJson()],
    'schema': schema.toJson(),
  };

  /// One self-contained HTML page: the schema diagram with tables and
  /// columns coloured by issue, a side panel per table with its statements,
  /// plans, call sites and suggested indexes, and a "Code → tables" view.
  /// It opens from `file://` with no network.
  String toHtml({String? title}) =>
      renderHtml(schema: schema, links: links, report: this, title: title);

  /// A Markdown page: summary, schema diagram, new issues by table,
  /// suggested indexes and, with a [baseline], the known issues.
  String toMarkdown() {
    final news = newReports;
    final known = knownReports;
    final groups = byTable(news);
    final tables = groups.keys.whereType<String>().toList()..sort();
    String plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

    final out = StringBuffer()
      ..writeln('# Query doctor report')
      ..writeln()
      ..write(
        news.isEmpty
            ? 'No new issues'
            : '${plural(news.length, 'statement')} with new issues',
      );
    if (baseline != null) {
      out.write(', ${plural(known.length, 'known statement')} in the baseline');
    }
    if (schema.tables.isNotEmpty) {
      out.write(
        ', touching ${tables.length} of '
        '${plural(schema.tables.length, 'table')}',
      );
    }
    out.writeln('.');

    if (schema.tables.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## Schema')
        ..writeln()
        ..writeln('```mermaid')
        ..write(schema.toMermaid(links: links))
        ..writeln('```');
      if (tables.isNotEmpty) {
        out
          ..writeln()
          ..writeln(
            'Tables with new issues: '
            '${tables.map((t) => '`$t`').join(', ')}.',
          );
      }
    }

    void entry(QueryReport r) {
      final kinds = {for (final i in r.issues) i.kind.name}.join(', ');
      out
        ..writeln()
        ..writeln(
          '- **$kinds**${r.callSite == null ? '' : ' at `${r.callSite}`'}',
        )
        ..writeln()
        ..writeln('  ```sql')
        ..writeln('  ${r.sql}')
        ..writeln('  ```')
        ..writeln()
        ..writeln('  ```text');
      for (final line in r.planText.split('\n')) {
        out.writeln('  $line');
      }
      out.writeln('  ```');
    }

    if (news.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## New issues by table');
      for (final t in [...tables, if (groups.containsKey(null)) null]) {
        out
          ..writeln()
          ..writeln(t == null ? '### Sorts without an index' : '### `$t`');
        groups[t]!.forEach(entry);
      }
    }

    final indexes = suggestedIndexes;
    if (indexes.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## Suggested indexes')
        ..writeln()
        ..writeln('```sql');
      var candidates = false;
      for (final s in indexes) {
        if (s.candidate && !candidates) {
          candidates = true;
          out.writeln(
            '-- Candidates read from WHERE / ORDER BY: check how selective '
            'the columns are first.',
          );
        }
        out.writeln(s.sql);
      }
      out.writeln('```');
    }

    if (known.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## Known issues (baseline)')
        ..writeln()
        ..writeln(
          '<details><summary>${plural(known.length, 'statement')}</summary>',
        )
        ..writeln();
      for (final r in known) {
        final kinds = {for (final i in r.issues) i.kind.name}.join(', ');
        out.writeln('- $kinds: `${r.sql}`');
      }
      out
        ..writeln()
        ..writeln('</details>');
    }
    return out.toString();
  }
}
