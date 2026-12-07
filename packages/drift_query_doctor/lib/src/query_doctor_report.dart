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
    this.includeTests = false,
    this.allowTables = const {},
  });

  /// The version of the [toJson] shape. It changes only when a field is
  /// removed or changes meaning; new fields can appear at any time.
  static const formatVersion = 1;

  /// The schema to draw; empty to leave the diagram out.
  final SchemaMap schema;

  /// Every recorded statement: with issues (new and known) and, when
  /// recorded with `recordAll`, clean ones.
  final List<QueryReport> reports;

  /// Whether statements run from test code ([QueryReport.isTestCallSite])
  /// count. By default they don't: they are listed apart as [testReports],
  /// and never flag a table, add a suggestion or fail a run.
  final bool includeTests;

  /// Tables that may be scanned: never given a suggested index.
  final Set<String> allowTables;

  /// The statements that count: from app code, or all with [includeTests].
  List<QueryReport> get countedReports => [
    for (final r in reports)
      if (includeTests || !r.isTestCallSite) r,
  ];

  /// Statements run from test code, listed apart unless [includeTests]:
  /// clean ones too, as the summary's `testStatements` counts them. The
  /// Markdown page lists only those with issues.
  List<QueryReport> get testReports => [
    if (!includeTests)
      for (final r in reports)
        if (r.isTestCallSite) r,
  ];

  /// Counted statements explained without issues, as recorded with
  /// `recordAll`. `INSERT`s are not explained: they are [insertReports].
  List<QueryReport> get cleanReports => [
    for (final r in countedReports)
      if (r.isChecked && r.issues.isEmpty) r,
  ];

  /// Counted `INSERT`s, recorded with `recordAll`: no plan, only the table
  /// they write.
  List<QueryReport> get insertReports => [
    for (final r in countedReports)
      if (!r.isChecked) r,
  ];

  /// Schema tables that no counted statement read with a plan: no `SELECT`,
  /// `UPDATE` or `DELETE` was checked against them. Includes
  /// [tablesOnlyWritten]. Without `recordAll`, clean reads are not recorded,
  /// so this is every table without issues.
  List<String> get tablesNotChecked {
    final checked = {
      for (final r in countedReports)
        if (r.isChecked) ...r.tables,
      for (final r in countedReports)
        for (final i in r.issues) ?i.table,
    };
    return [
      for (final t in schema.tables)
        if (!checked.contains(t.name)) t.name,
    ];
  }

  /// [tablesNotChecked] that counted code wrote to (an `INSERT`, recorded
  /// with `recordAll`), so only writes were seen.
  List<String> get tablesOnlyWritten {
    final written = {
      for (final r in countedReports)
        if (!r.isChecked && r.isWrite) ...r.tables,
    };
    return [
      for (final t in tablesNotChecked)
        if (written.contains(t)) t,
    ];
  }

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
      for (final r in countedReports)
        ?r.where((i) => (b?.accepts(r.sql, i) ?? false) == accepted),
    ];
  }

  /// Statements in [of] (default: [newReports]), keyed by the tables their
  /// issues are on ([QueryReport.tableOf]). A sort in a statement that reads
  /// several tables names none, so it is under `null`.
  Map<String?, List<QueryReport>> byTable([List<QueryReport>? of]) {
    final groups = <String?, List<QueryReport>>{};
    for (final r in of ?? newReports) {
      final tables = {for (final i in r.issues) r.tableOf(i)}..remove(null);
      for (final t in tables.isEmpty ? const <String?>[null] : tables) {
        (groups[t] ??= []).add(r);
      }
    }
    return groups;
  }

  /// Indexes that would likely remove the issues in [newReports]: firm ones
  /// from automatic indexes first, then candidates read from `WHERE` /
  /// `ORDER BY`, then low-value candidates. Columns that an existing index
  /// already starts with are left out, and so is a suggestion whose columns
  /// start another one on the same table: the longer index serves both.
  List<IndexSuggestion> get suggestedIndexes {
    final all = {for (final r in newReports) ...suggestionsFor(r)}.toList();
    bool prefixOfAnother(IndexSuggestion s) => all.any(
      (o) =>
          !identical(o, s) &&
          o.table == s.table &&
          o.lowValue == null &&
          o.columns.length > s.columns.length &&
          _startsWith(o.columns, s.columns),
    );
    final kept = [
      for (final s in all)
        if (!prefixOfAnother(s)) s,
    ];
    return [
      ...kept.where((s) => !s.candidate),
      ...kept.where((s) => s.candidate && s.lowValue == null),
      ...kept.where((s) => s.candidate && s.lowValue != null),
    ];
  }

  static bool _startsWith(List<String> list, List<String> prefix) {
    for (var i = 0; i < prefix.length; i++) {
      if (list[i] != prefix[i]) return false;
    }
    return true;
  }

  /// Suggestions for one statement, leaving out ones an existing index
  /// already covers and tables in [allowTables]. A candidate on a boolean
  /// column ([SchemaColumn.boolean]), or on the only column of a tiny table (a primary key plus one
  /// column), is marked [IndexSuggestion.lowValue].
  List<IndexSuggestion> suggestionsFor(QueryReport report) {
    final tables = {for (final t in schema.tables) t.name: t};
    final existing = {
      for (final t in schema.tables)
        for (final i in t.indexes) '${t.name}(${i.columns.join(',')}',
    };
    bool covered(IndexSuggestion s) {
      final prefix = '${s.table}(${s.columns.join(',')}';
      return existing.any((e) => e == prefix || e.startsWith('$prefix,'));
    }

    IndexSuggestion mark(IndexSuggestion s) {
      final table = tables[s.table];
      if (!s.candidate || table == null) return s;
      final flags = {
        for (final c in table.columns)
          if (c.boolean) c.name,
      };
      for (final c in s.columns) {
        if (flags.contains(c)) return s.markLowValue('boolean column $c');
      }
      final data = [
        for (final c in table.columns)
          if (c.primaryKey == 0) c.name,
      ];
      if (data.length == 1 &&
          s.columns.length == 1 &&
          s.columns[0] == data[0]) {
        return s.markLowValue('only column of a tiny table');
      }
      return s;
    }

    return [
      for (final s in IndexSuggestion.forReport(report))
        if (!covered(s) && !allowTables.contains(s.table)) mark(s),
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
      'insertStatements': insertReports.length,
      'testStatements': testReports.length,
      'newIssuesByKind': {
        for (final kind in IssueKind.values)
          kind.name: newIssues.where((i) => i.kind == kind).length,
      },
      'tablesWithNewIssues': byTable(news).keys.whereType<String>().toList()
        ..sort(),
      'suggestedIndexes': suggestedIndexes.length,
      'tables': schema.tables.length,
      'tablesNotChecked': tablesNotChecked,
      'tablesOnlyWritten': tablesOnlyWritten,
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
    'insertStatements': [
      for (final r in insertReports)
        {'sql': r.sql, 'callSite': r.callSite, 'tables': r.tables},
    ],
    'testStatements': [for (final r in testReports) r.toJson()],
    'suggestedIndexes': [for (final s in suggestedIndexes) s.toJson()],
    'schema': schema.toJson(),
  };

  /// One self-contained HTML page: the schema diagram with tables and
  /// columns coloured by issue, a side panel per table with its statements,
  /// plans, call sites and suggested indexes, and a "Code → tables" view.
  /// It opens from `file://` with no network.
  String toHtml({String? title}) =>
      renderHtml(schema: schema, links: links, report: this, title: title);

  /// Where [r] ran, for the Markdown page: ` at `call site``, with
  /// `(stream)` for a traced stream query, or the stream label.
  static String _at(QueryReport r) {
    final site = r.callSite;
    if (site != null) return ' at `$site`${r.isStream ? ' (stream)' : ''}';
    return r.isStream ? ': ${QueryReport.streamLabel}' : '';
  }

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
    final tests = testReports.where((r) => r.issues.isNotEmpty).toList();
    if (tests.isNotEmpty) {
      out
        ..writeln()
        ..writeln(
          '${plural(tests.length, 'statement')} with issues ran only from '
          'test code; they are listed at the end and not counted. Pass '
          '--include-tests to count them.',
        );
    }
    final notChecked = tablesNotChecked;
    final onlyWritten = tablesOnlyWritten.toSet();
    // Only with `recordAll` do clean reads and INSERTs show up at all.
    final recordedAll = cleanReports.isNotEmpty || insertReports.isNotEmpty;
    if (recordedAll && notChecked.isNotEmpty) {
      String names(Iterable<String> t) => t.map((n) => '`$n`').join(', ');
      final unread = notChecked.where((t) => !onlyWritten.contains(t));
      out
        ..writeln()
        ..writeln(
          'Not checked (no statement read them): '
          '${unread.isEmpty ? 'none' : names(unread)}.'
          '${onlyWritten.isEmpty ? '' : ' Only writes seen: '
                    '${names(onlyWritten)}.'}',
        );
    }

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
        ..writeln('- **$kinds**${_at(r)}')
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
      var candidates = false, low = false;
      for (final s in indexes) {
        if (s.candidate && !candidates) {
          candidates = true;
          out.writeln(
            '-- Candidates read from WHERE / ORDER BY: check how selective '
            'the columns are first.',
          );
        }
        if (s.lowValue != null && !low) {
          low = true;
          out.writeln('-- Low value: probably not worth an index.');
        }
        out.writeln(s.lowValue == null ? s.sql : '${s.sql} -- ${s.lowValue}');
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
    if (tests.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## From test code only (not counted)')
        ..writeln();
      for (final r in tests) {
        final kinds = {for (final i in r.issues) i.kind.name}.join(', ');
        out.writeln('- $kinds: `${r.sql}`${_at(r)}');
      }
    }
    return out.toString();
  }
}
