import 'plan_analyzer.dart';
import 'query_doctor.dart';

/// Issues that are known and accepted, so a CI gate fails only on new ones.
///
/// An entry is one issue kind on one table for one SQL statement. If the
/// statement changes, its issues count as new again. Whitespace differences
/// in the SQL are ignored.
///
/// Write one with `dart run drift_query_doctor report DIR --baseline FILE
/// --update-baseline`, commit it, then gate with `--baseline FILE --fail`.
class Baseline {
  /// Accepts exactly [entries].
  const Baseline(this.entries);

  /// Accepts every issue in [reports].
  factory Baseline.fromReports(Iterable<QueryReport> reports) => Baseline({
    for (final r in reports)
      for (final i in r.issues)
        BaselineEntry(sql: _normalize(r.sql), kind: i.kind, table: i.table),
  });

  /// Reads a baseline file written by [toJson].
  ///
  /// Throws a [FormatException] for an unknown `version`.
  factory Baseline.fromJson(Map<String, Object?> json) {
    final version = json['version'];
    if (version != formatVersion) {
      throw FormatException('Unsupported baseline version: $version');
    }
    return Baseline({
      for (final e in (json['accepted']! as List).cast<Map<String, Object?>>())
        BaselineEntry(
          sql: _normalize(e['sql']! as String),
          kind: IssueKind.values.byName(e['kind']! as String),
          table: e['table'] as String?,
        ),
    });
  }

  /// The version written to and expected in baseline files.
  static const formatVersion = 1;

  /// The accepted issues.
  final Set<BaselineEntry> entries;

  /// Whether [issue] in the statement [sql] is accepted.
  bool accepts(String sql, QueryIssue issue) => entries.contains(
    BaselineEntry(sql: _normalize(sql), kind: issue.kind, table: issue.table),
  );

  /// Sorted, so the file diffs cleanly in code review.
  Map<String, Object?> toJson() {
    final sorted = entries.toList()
      ..sort(
        (a, b) => [a.sql, a.kind.name, a.table ?? '']
            .join('\u0000')
            .compareTo([b.sql, b.kind.name, b.table ?? ''].join('\u0000')),
      );
    return {
      'version': formatVersion,
      'accepted': [
        for (final e in sorted)
          {'sql': e.sql, 'kind': e.kind.name, 'table': e.table},
      ],
    };
  }

  static String _normalize(String sql) =>
      sql.trim().replaceAll(RegExp(r'\s+'), ' ');
}

/// One accepted issue in a [Baseline].
class BaselineEntry {
  /// An accepted [kind] of issue on [table] in [sql].
  const BaselineEntry({
    required this.sql,
    required this.kind,
    required this.table,
  });

  /// The statement, with whitespace collapsed.
  final String sql;

  /// The kind of issue.
  final IssueKind kind;

  /// The table, or null for a temp B-tree.
  final String? table;

  @override
  bool operator ==(Object other) =>
      other is BaselineEntry &&
      other.sql == sql &&
      other.kind == kind &&
      other.table == table;

  @override
  int get hashCode => Object.hash(sql, kind, table);
}
