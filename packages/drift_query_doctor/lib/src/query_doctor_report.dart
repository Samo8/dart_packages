import 'index_suggestion.dart';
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
  const QueryDoctorReport({
    required this.schema,
    required this.reports,
    this.links = const {},
  });

  final SchemaMap schema;
  final List<QueryReport> reports;

  /// Convention joins to draw in the diagram; see [SchemaMap.toMermaid].
  final Map<String, String> links;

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

  /// Indexes that would likely remove the issues: firm ones from automatic
  /// indexes first, then candidates read from `WHERE` / `ORDER BY`. Columns
  /// that an existing index already starts with are left out.
  List<IndexSuggestion> get suggestedIndexes {
    final existing = {
      for (final t in schema.tables)
        for (final i in t.indexes) '${t.name}(${i.columns.join(',')}',
    };
    bool covered(IndexSuggestion s) {
      final prefix = '${s.table}(${s.columns.join(',')}';
      return existing.any((e) => e == prefix || e.startsWith('$prefix,'));
    }

    final all = {
      for (final r in reports) ...IndexSuggestion.forReport(r),
    }.where((s) => !covered(s)).toList();
    return [
      ...all.where((s) => !s.candidate),
      ...all.where((s) => s.candidate),
    ];
  }

  Map<String, Object?> toJson() => {
    'schema': schema.toJson(),
    'issues': [for (final r in reports) r.toJson()],
    'suggestedIndexes': [for (final s in suggestedIndexes) s.toJson()],
  };

  String toMarkdown() {
    final groups = byTable;
    final tables = groups.keys.whereType<String>().toList()..sort();
    final count =
        '${reports.length} statement${reports.length == 1 ? '' : 's'} with '
        'issues';
    final out = StringBuffer()
      ..writeln('# Query doctor report')
      ..writeln();
    if (schema.tables.isEmpty) {
      out.writeln('$count.');
    } else {
      out
        ..writeln(
          '$count, touching ${tables.length} of ${schema.tables.length} '
          'tables.',
        )
        ..writeln()
        ..writeln('## Schema')
        ..writeln()
        ..writeln('```mermaid')
        ..write(schema.toMermaid(links: links))
        ..writeln('```')
        ..writeln()
        ..writeln(
          tables.isEmpty
              ? 'No table has issues.'
              : 'Tables with issues: ${tables.map((t) => '`$t`').join(', ')}.',
        );
    }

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
    return out.toString();
  }
}
