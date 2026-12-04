import 'plan_analyzer.dart';
import 'query_doctor.dart';
import 'schema_map.dart';

/// A report for developers and agents: the schema diagram, issues grouped by
/// table and suggested indexes.
///
/// ```dart
/// final report = QueryDoctorReport(
///   schema: await SchemaMap.read(db),
///   reports: doctor.reports,
/// );
/// File('QUERY_DOCTOR.md').writeAsStringSync(report.toMarkdown());
/// ```
class QueryDoctorReport {
  const QueryDoctorReport({required this.schema, required this.reports});

  final SchemaMap schema;
  final List<QueryReport> reports;

  /// Statements with issues, keyed by the tables they touch. Statements whose
  /// only issue is a temp B-tree, which names no table, are under `null`.
  Map<String?, List<QueryReport>> get byTable {
    final groups = <String?, List<QueryReport>>{};
    for (final r in reports) {
      final tables = {for (final i in r.issues) i.table}..remove(null);
      for (final t in tables.isEmpty ? const <String?>[null] : tables) {
        (groups[t] ??= []).add(r);
      }
    }
    return groups;
  }

  /// `CREATE INDEX` statements for the columns sqlite built automatic indexes
  /// on. Full scans carry no column list in the plan, so they get none.
  List<String> get suggestedIndexes => {
    for (final r in reports)
      for (final i in r.issues) ?suggestIndex(i),
  }.toList();

  Map<String, Object?> toJson() => {
    'schema': schema.toJson(),
    'issues': [for (final r in reports) r.toJson()],
    'suggestedIndexes': suggestedIndexes,
  };

  String toMarkdown() {
    final groups = byTable;
    final tables = groups.keys.whereType<String>().toList()..sort();
    final out = StringBuffer()
      ..writeln('# Query doctor report')
      ..writeln()
      ..writeln(
        '${reports.length} statement${reports.length == 1 ? '' : 's'} with '
        'issues, touching ${tables.length} of ${schema.tables.length} '
        'tables.',
      )
      ..writeln()
      ..writeln('## Schema')
      ..writeln()
      ..writeln('```mermaid')
      ..write(schema.toMermaid())
      ..writeln('```')
      ..writeln()
      ..writeln(
        tables.isEmpty
            ? 'No table has issues.'
            : 'Tables with issues: ${tables.map((t) => '`$t`').join(', ')}.',
      );

    void section(String title, List<QueryReport> rs) {
      out
        ..writeln()
        ..writeln('### $title');
      for (final r in rs) {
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
    }

    if (reports.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## Issues by table');
      for (final t in tables) {
        section('`$t`', groups[t]!);
      }
      if (groups[null] case final sortOnly?) {
        section('Sorts without an index', sortOnly);
      }
    }

    final indexes = suggestedIndexes;
    if (indexes.isNotEmpty) {
      out
        ..writeln()
        ..writeln('## Suggested indexes')
        ..writeln()
        ..writeln('```sql');
      indexes.forEach(out.writeln);
      out.writeln('```');
    }
    return out.toString();
  }

  static final _automaticColumns = RegExp(r'AUTOMATIC .*INDEX \((.+)\)$');

  /// A `CREATE INDEX` statement for an [IssueKind.automaticIndex] issue,
  /// built from the columns in its plan detail, e.g. `(label=? AND kind=?)`.
  static String? suggestIndex(QueryIssue issue) {
    final table = issue.table;
    if (issue.kind != IssueKind.automaticIndex || table == null) return null;
    final match = _automaticColumns.firstMatch(issue.detail);
    if (match == null) return null;
    final columns = [
      for (final term in match.group(1)!.split(' AND '))
        RegExp(r'^\w+').stringMatch(term.trim()),
    ].whereType<String>().toList();
    if (columns.isEmpty) return null;
    return 'CREATE INDEX ${table}_${columns.join('_')} '
        'ON $table (${columns.join(', ')});';
  }
}
