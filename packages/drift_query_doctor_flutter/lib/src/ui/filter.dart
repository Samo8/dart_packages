import 'package:drift_query_doctor/drift_query_doctor.dart';

import '../store.dart';

/// Which call sites a list shows.
enum SourceFilter {
  /// App code and test code.
  all,

  /// App code only.
  app,

  /// Test code only.
  test,
}

/// What the statements list shows.
class StatementFilter {
  /// A filter; the default shows app statements with issues.
  const StatementFilter({
    this.issuesOnly = true,
    this.kinds = const {},
    this.table,
    this.source = SourceFilter.all,
    this.search = '',
  });

  /// Only statements with issues.
  final bool issuesOnly;

  /// Only statements with an issue of one of these kinds; all when empty.
  final Set<IssueKind> kinds;

  /// Only statements that read, write or have an issue on this table.
  final String? table;

  /// Only app or test call sites.
  final SourceFilter source;

  /// Only statements whose SQL, tables or call site contain this, ignoring
  /// case.
  final String search;

  /// A copy with the given fields replaced. Pass [clearTable] to drop
  /// [table].
  StatementFilter copyWith({
    bool? issuesOnly,
    Set<IssueKind>? kinds,
    String? table,
    bool clearTable = false,
    SourceFilter? source,
    String? search,
  }) => StatementFilter(
    issuesOnly: issuesOnly ?? this.issuesOnly,
    kinds: kinds ?? this.kinds,
    table: clearTable ? null : table ?? this.table,
    source: source ?? this.source,
    search: search ?? this.search,
  );

  /// Whether [entry] passes.
  bool accepts(StatementEntry entry) {
    final report = entry.report;
    if (issuesOnly && !entry.hasIssues) return false;
    if (kinds.isNotEmpty &&
        !(report?.issues.any((i) => kinds.contains(i.kind)) ?? false)) {
      return false;
    }
    if (table != null && !tablesOf(entry).contains(table)) return false;
    switch (source) {
      case SourceFilter.app when entry.isTest:
      case SourceFilter.test when !entry.isTest:
        return false;
      case _:
    }
    final q = search.trim().toLowerCase();
    if (q.isEmpty) return true;
    return entry.sql.toLowerCase().contains(q) ||
        tablesOf(entry).any((t) => t.toLowerCase().contains(q)) ||
        (report?.callSite?.toLowerCase().contains(q) ?? false);
  }

  /// The entries that pass, in their order.
  List<StatementEntry> apply(Iterable<StatementEntry> entries) => [
    for (final e in entries)
      if (accepts(e)) e,
  ];
}

/// The tables [entry] reads or writes, or has an issue on.
Set<String> tablesOf(StatementEntry entry) {
  final report = entry.report;
  if (report == null) return const {};
  return {...report.tables, for (final i in report.issues) ?report.tableOf(i)};
}
