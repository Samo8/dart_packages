/// One row of `EXPLAIN QUERY PLAN` output.
///
/// sqlite returns `(id, parent, notused, detail)`. Only [detail] is used for
/// analysis; [id] and [parent] keep the tree shape for reports.
class PlanRow {
  /// A plan row as sqlite returns it.
  const PlanRow({required this.id, required this.parent, required this.detail});

  /// Reads a row as returned by sqlite or drift (`id`, `parent`, `detail`).
  factory PlanRow.fromMap(Map<String, Object?> map) => PlanRow(
    id: map['id']! as int,
    parent: map['parent']! as int,
    detail: map['detail']! as String,
  );

  /// The row's id; children name it as [parent].
  final int id;

  /// The id of the row this one is nested under; 0 at the top.
  final int parent;

  /// What sqlite does at this step, e.g. `SCAN items`.
  final String detail;

  @override
  String toString() => 'PlanRow($id, $parent, $detail)';
}

/// What kind of problem a plan row shows.
enum IssueKind {
  /// `SCAN <table>`: every row of the table is read.
  fullScan,

  /// `USE TEMP B-TREE FOR ...`: results are sorted or grouped without an
  /// index.
  tempBTree,

  /// `... USING AUTOMATIC ... INDEX`: sqlite builds a throwaway index on
  /// every run because no real one fits.
  automaticIndex,
}

/// A problem found in a query plan.
class QueryIssue {
  /// An issue of [kind] on [table], found in plan row [detail].
  const QueryIssue({
    required this.kind,
    required this.table,
    required this.detail,
  });

  /// What kind of problem this is.
  final IssueKind kind;

  /// The real table name, with aliases resolved. Null for [IssueKind.tempBTree],
  /// whose plan row names no table.
  final String? table;

  /// The plan row's `detail` text, as sqlite wrote it.
  final String detail;

  @override
  bool operator ==(Object other) =>
      other is QueryIssue &&
      other.kind == kind &&
      other.table == table &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(kind, table, detail);

  @override
  String toString() => 'QueryIssue(${kind.name}, $table, $detail)';
}

/// Turns `EXPLAIN QUERY PLAN` rows into [QueryIssue]s.
///
/// Pure: needs no database, so it can be tested with recorded plans.
/// It is strict on purpose: `SELECT * FROM t` with no `WHERE` is reported as
/// a full scan. Put small lookup tables in [allowTables] to silence them.
class PlanAnalyzer {
  /// An analyzer that skips [allowTables] and, if given, reports only
  /// [knownTables].
  const PlanAnalyzer({this.allowTables = const {}, this.knownTables});

  /// Tables whose issues are never reported.
  final Set<String> allowTables;

  /// If set, only scans of these tables are reported. Anything else the plan
  /// scans (CTEs, subqueries, views) is skipped.
  final Set<String>? knownTables;

  /// Returns the issues in [rows], in plan order.
  ///
  /// sqlite names tables by their alias in the plan (`SCAN t0`). Pass the
  /// query's [sql] so aliases from `FROM` and `JOIN` clauses map back to
  /// real table names.
  List<QueryIssue> analyze(List<PlanRow> rows, {String? sql}) {
    final aliases = sql == null ? const <String, String>{} : _aliases(sql);
    // Names sqlite builds itself (CTEs, subqueries in FROM); never tables.
    final virtual = <String>{};
    final issues = <QueryIssue>[];
    // Whether the plan reads any table that is not sqlite's own.
    var readsUserTable = false;

    for (final row in rows) {
      final detail = row.detail;

      final declared = _declared.firstMatch(detail);
      if (declared != null) {
        virtual.add(_unquote(declared.group(1)!));
        continue;
      }
      if (_tableRow.firstMatch(detail) case final m?) {
        final name = _unquote(m.group(1)!);
        if (!_isInternal(aliases[name] ?? name)) readsUserTable = true;
      }

      final QueryIssue? issue;
      if (_tempBTree.hasMatch(detail)) {
        issue = QueryIssue(
          kind: IssueKind.tempBTree,
          table: null,
          detail: detail,
        );
      } else if (_automaticIndex.firstMatch(detail) case final m?) {
        issue = _tableIssue(
          IssueKind.automaticIndex,
          m.group(1)!,
          detail,
          aliases,
          virtual,
        );
      } else if (_scan.firstMatch(detail) case final m?) {
        issue = _tableIssue(
          IssueKind.fullScan,
          m.group(1)!,
          detail,
          aliases,
          virtual,
        );
      } else {
        issue = null;
      }
      if (issue != null) issues.add(issue);
    }
    // A query on sqlite's own tables only, such as a schema lookup: its temp
    // B-trees are not the app's problem either.
    return readsUserTable ? issues : const [];
  }

  /// sqlite's own tables (`sqlite_schema`, `sqlite_master`, `sqlite_stat1`,
  /// ...) and table-valued pragmas (`pragma_table_info`).
  static bool _isInternal(String table) {
    final lower = table.toLowerCase();
    return lower.startsWith('sqlite_') || lower.startsWith('pragma_');
  }

  /// The user tables [rows] read, by real name: aliases resolved through
  /// [sql], sqlite's own tables, CTEs and subqueries left out, and limited
  /// to [knownTables] when set. [allowTables] does not apply: an allowed
  /// table is still read.
  Set<String> tablesRead(List<PlanRow> rows, {String? sql}) {
    final aliases = sql == null ? const <String, String>{} : _aliases(sql);
    final virtual = <String>{};
    final tables = <String>{};
    for (final row in rows) {
      if (_declared.firstMatch(row.detail) case final d?) {
        virtual.add(_unquote(d.group(1)!));
        continue;
      }
      final m = _tableRow.firstMatch(row.detail);
      if (m == null) continue;
      final name = _unquote(m.group(1)!);
      if (name.startsWith('(') || virtual.contains(name)) continue;
      final table = aliases[name] ?? name;
      if (_isInternal(table)) continue;
      if (knownTables case final known? when !known.contains(table)) continue;
      tables.add(table);
    }
    return tables;
  }

  QueryIssue? _tableIssue(
    IssueKind kind,
    String rawName,
    String detail,
    Map<String, String> aliases,
    Set<String> virtual,
  ) {
    final name = _unquote(rawName);
    if (name.startsWith('(') || virtual.contains(name)) return null;
    final table = aliases[name] ?? name;
    if (_isInternal(table) || allowTables.contains(table)) return null;
    final known = knownTables;
    if (known != null && !known.contains(table)) return null;
    return QueryIssue(kind: kind, table: table, detail: detail);
  }

  // `SCAN a`, `SCAN "t0"`, `SCAN (subquery-1)`; not index scans or
  // `SCAN CONSTANT ROW`.
  static final _scan = RegExp(r'^SCAN ("[^"]+"|\S+)$');
  static final _automaticIndex = RegExp(
    r'^SEARCH ("[^"]+"|\S+) USING AUTOMATIC ',
  );
  // Any row that reads a table: `SCAN x`, `SEARCH x USING ...`. Not
  // `SCAN CONSTANT ROW`, which reads nothing.
  static final _tableRow = RegExp(
    r'^(?:SCAN|SEARCH) (?!CONSTANT ROW$)("[^"]+"|\S+)',
  );
  static final _tempBTree = RegExp(r'^USE TEMP B-TREE ');
  static final _declared = RegExp(r'^(?:MATERIALIZE|CO-ROUTINE) ("[^"]+"|\S+)');

  // `FROM a`, `JOIN "b" "t1"`, `FROM a AS x`, `UPDATE a`, `DELETE FROM a`.
  // The alias is a lookahead so `FROM a JOIN b x` still sees `JOIN b x`.
  static final _tableRef = RegExp(
    r'\b(?:FROM|JOIN|UPDATE|INTO)\s+("[^"]+"|\w+)'
    r'(?=(?:\s+(?:AS\s+)?("[^"]+"|\w+))?)',
    caseSensitive: false,
  );

  static const _keywords = {
    'WHERE',
    'ON',
    'USING',
    'JOIN',
    'INNER',
    'LEFT',
    'RIGHT',
    'FULL',
    'CROSS',
    'NATURAL',
    'OUTER',
    'GROUP',
    'ORDER',
    'LIMIT',
    'HAVING',
    'WINDOW',
    'SET',
    'UNION',
    'EXCEPT',
    'INTERSECT',
    'INDEXED',
    'NOT',
    'RETURNING',
    'VALUES',
    'DEFAULT',
    'SELECT',
    'WITH',
    'AS',
  };

  static Map<String, String> _aliases(String sql) {
    final aliases = <String, String>{};
    for (final m in _tableRef.allMatches(sql)) {
      final alias = m.group(2);
      if (alias == null) continue;
      if (!alias.startsWith('"') && _keywords.contains(alias.toUpperCase())) {
        continue;
      }
      aliases[_unquote(alias)] = _unquote(m.group(1)!);
    }
    return aliases;
  }

  static String _unquote(String name) =>
      name.length >= 2 && name.startsWith('"') && name.endsWith('"')
      ? name.substring(1, name.length - 1).replaceAll('""', '"')
      : name;
}
