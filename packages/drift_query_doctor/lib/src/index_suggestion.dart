import 'plan_analyzer.dart';
import 'query_doctor.dart';

/// A `CREATE INDEX` that would likely remove an issue.
class IndexSuggestion {
  /// An index on [table] over [columns], in that order.
  const IndexSuggestion({
    required this.table,
    required this.columns,
    required this.candidate,
    this.lowValue,
  });

  /// Reads a suggestion back from [toJson].
  factory IndexSuggestion.fromJson(Map<String, Object?> json) =>
      IndexSuggestion(
        table: json['table']! as String,
        columns: (json['columns']! as List).cast<String>(),
        candidate: json['candidate']! as bool,
        lowValue: json['lowValue'] as String?,
      );

  /// The table to index.
  final String table;

  /// The columns, in index order: equality columns first.
  final List<String> columns;

  /// True when read from the query's `WHERE` and `ORDER BY` text rather than
  /// from an index sqlite built itself. Check how selective the columns are
  /// before adding it.
  final bool candidate;

  /// Why this candidate is unlikely to help, or null. For example, a
  /// boolean column (compared to `0`, `1`, `TRUE` or `FALSE`, or used bare)
  /// splits a table into two halves, and a tiny table is cheap to scan.
  /// Such suggestions are ranked last.
  final String? lowValue;

  /// A copy marked [lowValue] with [reason], keeping an earlier reason.
  IndexSuggestion markLowValue(String reason) => IndexSuggestion(
    table: table,
    columns: columns,
    candidate: candidate,
    lowValue: lowValue ?? reason,
  );

  /// The index name, `<table>_<columns>`, with characters other than
  /// letters, digits and `_` replaced by `_`.
  String get name =>
      '${table}_${columns.join('_')}'.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');

  /// The `CREATE INDEX` statement. Names that need it are quoted.
  String get sql =>
      'CREATE INDEX ${_quote(name)} ON ${_quote(table)} '
      '(${columns.map(_quote).join(', ')});';

  /// [identifier] as is when sqlite reads it as a plain name, else in
  /// double quotes: names with other characters, and keywords such as
  /// `order` or `group`.
  static String _quote(String identifier) =>
      _plain.hasMatch(identifier) &&
          !_keywords.contains(identifier.toUpperCase())
      ? identifier
      : '"${identifier.replaceAll('"', '""')}"';

  static final _plain = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  /// sqlite's keywords: https://sqlite.org/lang_keywords.html
  static const _keywords = {
    'ABORT',
    'ACTION',
    'ADD',
    'AFTER',
    'ALL',
    'ALTER',
    'ALWAYS',
    'ANALYZE',
    'AND',
    'AS',
    'ASC',
    'ATTACH',
    'AUTOINCREMENT',
    'BEFORE',
    'BEGIN',
    'BETWEEN',
    'BY',
    'CASCADE',
    'CASE',
    'CAST',
    'CHECK',
    'COLLATE',
    'COLUMN',
    'COMMIT',
    'CONFLICT',
    'CONSTRAINT',
    'CREATE',
    'CROSS',
    'CURRENT',
    'CURRENT_DATE',
    'CURRENT_TIME',
    'CURRENT_TIMESTAMP',
    'DATABASE',
    'DEFAULT',
    'DEFERRABLE',
    'DEFERRED',
    'DELETE',
    'DESC',
    'DETACH',
    'DISTINCT',
    'DO',
    'DROP',
    'EACH',
    'ELSE',
    'END',
    'ESCAPE',
    'EXCEPT',
    'EXCLUDE',
    'EXCLUSIVE',
    'EXISTS',
    'EXPLAIN',
    'FAIL',
    'FILTER',
    'FIRST',
    'FOLLOWING',
    'FOR',
    'FOREIGN',
    'FROM',
    'FULL',
    'GENERATED',
    'GLOB',
    'GROUP',
    'GROUPS',
    'HAVING',
    'IF',
    'IGNORE',
    'IMMEDIATE',
    'IN',
    'INDEX',
    'INDEXED',
    'INITIALLY',
    'INNER',
    'INSERT',
    'INSTEAD',
    'INTERSECT',
    'INTO',
    'IS',
    'ISNULL',
    'JOIN',
    'KEY',
    'LAST',
    'LEFT',
    'LIKE',
    'LIMIT',
    'MATCH',
    'MATERIALIZED',
    'NATURAL',
    'NO',
    'NOT',
    'NOTHING',
    'NOTNULL',
    'NULL',
    'NULLS',
    'OF',
    'OFFSET',
    'ON',
    'OR',
    'ORDER',
    'OTHERS',
    'OUTER',
    'OVER',
    'PARTITION',
    'PLAN',
    'PRAGMA',
    'PRECEDING',
    'PRIMARY',
    'QUERY',
    'RAISE',
    'RANGE',
    'RECURSIVE',
    'REFERENCES',
    'REGEXP',
    'REINDEX',
    'RELEASE',
    'RENAME',
    'REPLACE',
    'RESTRICT',
    'RETURNING',
    'RIGHT',
    'ROLLBACK',
    'ROW',
    'ROWS',
    'SAVEPOINT',
    'SELECT',
    'SET',
    'TABLE',
    'TEMP',
    'TEMPORARY',
    'THEN',
    'TIES',
    'TO',
    'TRANSACTION',
    'TRIGGER',
    'UNBOUNDED',
    'UNION',
    'UNIQUE',
    'UPDATE',
    'USING',
    'VACUUM',
    'VALUES',
    'VIEW',
    'VIRTUAL',
    'WHEN',
    'WHERE',
    'WINDOW',
    'WITH',
    'WITHOUT',
  };

  /// The suggestion as JSON, including its [sql].
  Map<String, Object?> toJson() => {
    'table': table,
    'columns': columns,
    'candidate': candidate,
    'lowValue': lowValue,
    'sql': sql,
  };

  @override
  bool operator ==(Object other) =>
      other is IndexSuggestion &&
      other.table == table &&
      other.candidate == candidate &&
      other.columns.join('\u0000') == columns.join('\u0000');

  @override
  int get hashCode => Object.hash(table, candidate, Object.hashAll(columns));

  @override
  String toString() => [
    sql,
    if (candidate) ' -- candidate',
    if (lowValue != null) ', low value: $lowValue',
  ].join();

  /// Suggestions for every issue in [report].
  ///
  /// An automatic index names its columns in the plan, so it gives a firm
  /// suggestion. A full scan or temp B-tree gives a candidate built from the
  /// equality and `IN` columns of a simple `WHERE`, then the `ORDER BY`
  /// columns. Anything less simple (joins, subqueries, `OR`, function calls)
  /// gives none.
  static List<IndexSuggestion> forReport(QueryReport report) {
    final out = <IndexSuggestion>{};
    for (final issue in report.issues) {
      if (forAutomaticIndex(issue) case final s?) out.add(s);
    }
    final hasScanOrSort = report.issues.any(
      (i) => i.kind == IssueKind.fullScan || i.kind == IssueKind.tempBTree,
    );
    if (hasScanOrSort) {
      final tables = {for (final i in report.issues) ?i.table};
      if (fromSql(report.sql) case final s?
          when (tables.isEmpty || tables.contains(s.table)) &&
              // One index per statement: the one sqlite built wins.
              !out.any((f) => f.table == s.table)) {
        out.add(s);
      }
    }
    return out.toList();
  }

  static final _automaticColumns = RegExp(r'AUTOMATIC .*INDEX \((.+)\)$');

  /// The index sqlite built for an [IssueKind.automaticIndex] issue, from
  /// its plan detail, e.g. `(label=? AND kind>?)`.
  static IndexSuggestion? forAutomaticIndex(QueryIssue issue) {
    final table = issue.table;
    if (issue.kind != IssueKind.automaticIndex || table == null) return null;
    final match = _automaticColumns.firstMatch(issue.detail);
    if (match == null) return null;
    final columns = [
      for (final term in match.group(1)!.split(' AND '))
        ?RegExp(r'^\w+').stringMatch(term.trim()),
    ];
    if (columns.isEmpty) return null;
    return IndexSuggestion(table: table, columns: columns, candidate: false);
  }

  static final _name = r'(?:"(?:[^"]|"")+"|\w+)';
  static final _strings = RegExp(r"'(?:[^']|'')*'");
  static final _select = RegExp(r'\bSELECT\b', caseSensitive: false);
  static final _table = RegExp(
    '\\b(?:FROM|UPDATE)\\s+($_name)(?:\\s+(?:AS\\s+)?($_name))?',
    caseSensitive: false,
  );
  static final _join = RegExp(
    r'\bJOIN\b|\bFROM\s+\S+(?:\s+\S+)?\s*,',
    caseSensitive: false,
  );
  static final _where = RegExp(
    r'\bWHERE\b(.*?)(?=\bGROUP\s+BY\b|\bORDER\s+BY\b|\bLIMIT\b|\bRETURNING\b|$)',
    caseSensitive: false,
    dotAll: true,
  );
  static final _orderBy = RegExp(
    r'\bORDER\s+BY\b(.*?)(?=\bLIMIT\b|\bRETURNING\b|$)',
    caseSensitive: false,
    dotAll: true,
  );
  static final _or = RegExp(r'\bOR\b', caseSensitive: false);
  static final _inList = RegExp(r'\bIN\s*\(', caseSensitive: false);
  static final _and = RegExp(r'\s+AND\s+', caseSensitive: false);
  static final _between = RegExp(
    r'\bBETWEEN\s+\S+\s+AND\s+\S+',
    caseSensitive: false,
  );
  static final _eqTerm = RegExp(
    '^(?:$_name\\.)?($_name)\\s*(?:==?|IN\\b|IS\\b(?!\\s+NOT\\b))',
    caseSensitive: false,
  );
  static final _boolTerm = RegExp(
    '^(?:$_name\\.)?($_name)\\s*(?:==?|IS)\\s*(?:0|1|TRUE|FALSE)\$',
    caseSensitive: false,
  );
  // Not a number: `WHERE 1` names no column.
  static final _bareTerm = RegExp(
    '^(?:NOT\\s+)?(?:$_name\\.)?(?!\\d)($_name)\$',
    caseSensitive: false,
  );
  static final _orderTerm = RegExp(
    '^(?:$_name\\.)?($_name)(?:\\s+(?:ASC|DESC)\\b)?(?:\\s+NULLS\\s+(?:FIRST|LAST))?\$',
    caseSensitive: false,
  );

  /// A candidate index from a single-table statement, as drift writes them:
  /// `SELECT * FROM "t" WHERE "a" = ? AND "b" IN (?, ?) ORDER BY "c" DESC`
  /// gives `(a, b, c)`.
  static IndexSuggestion? fromSql(String sql) {
    // Literals could hide keywords; their content never matters here.
    final text = sql
        .replaceAll(_strings, '?')
        .trim()
        .replaceFirst(RegExp(r';$'), '');
    if (_select.allMatches(text).length > 1 || _join.hasMatch(text)) {
      return null;
    }
    final table = _table.firstMatch(text);
    if (table == null) return null;

    final columns = <String>[];
    String? lowValue;
    if (_where.firstMatch(text) case final m?) {
      final where = m.group(1)!.trim();
      // OR, function calls and grouping parentheses: no simple prefix.
      if (_or.hasMatch(where) || where.replaceAll(_inList, '').contains('(')) {
        return null;
      }
      // `x BETWEEN 0 AND 10` is one range term, not two.
      for (final raw in where.replaceAll(_between, 'BETWEEN ?').split(_and)) {
        final term = raw.trim();
        if (_boolTerm.firstMatch(term) case final t?) {
          lowValue ??= 'boolean column ${_unquote(t.group(1)!)}';
        } else if (_bareTerm.firstMatch(term) case final t?) {
          // `WHERE "done"`: no index can serve it, and the column is a flag.
          lowValue ??= 'boolean column ${_unquote(t.group(1)!)}';
          continue;
        }
        if (_eqTerm.firstMatch(term) case final t?) {
          columns.add(_unquote(t.group(1)!));
        }
        // Ranges, LIKE, != and the like stay out: an index can use at most
        // one of them, after the equality columns.
      }
    }
    if (_orderBy.firstMatch(text) case final m?) {
      for (final term in m.group(1)!.split(',')) {
        final t = _orderTerm.firstMatch(term.trim());
        if (t == null) break; // An expression: later columns cannot help.
        final column = _unquote(t.group(1)!);
        if (!columns.contains(column)) columns.add(column);
      }
    }
    if (columns.isEmpty) return null;
    return IndexSuggestion(
      table: _unquote(table.group(1)!),
      columns: columns,
      candidate: true,
      lowValue: lowValue,
    );
  }

  static String _unquote(String name) =>
      name.length >= 2 && name.startsWith('"') && name.endsWith('"')
      ? name.substring(1, name.length - 1).replaceAll('""', '"')
      : name;
}
