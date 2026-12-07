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

/// The order of the statements list.
enum StatementSort {
  /// Statements with open issues first, then by runs × typical time.
  impact,

  /// The most recently seen first.
  newest,

  /// The most runs first.
  mostRuns,
}

/// What the statements list shows.
class StatementFilter {
  /// A filter; the default shows app statements with issues that are not
  /// accepted, by impact. App code first matches the CLI, which counts test
  /// call sites apart.
  const StatementFilter({
    this.issuesOnly = true,
    this.kinds = const {},
    this.table,
    this.source = SourceFilter.app,
    this.search = '',
    this.sort = StatementSort.impact,
  });

  /// Only statements with issues that are not accepted.
  final bool issuesOnly;

  /// The order.
  final StatementSort sort;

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
    StatementSort? sort,
  }) => StatementFilter(
    issuesOnly: issuesOnly ?? this.issuesOnly,
    kinds: kinds ?? this.kinds,
    table: clearTable ? null : table ?? this.table,
    source: source ?? this.source,
    search: search ?? this.search,
    sort: sort ?? this.sort,
  );

  /// Whether [entry] passes. [isAccepted] tells which statements' issues
  /// are accepted; see `InspectorStore.isAccepted`.
  bool accepts(
    StatementEntry entry, [
    bool Function(StatementEntry entry)? isAccepted,
  ]) {
    final report = entry.report;
    if (issuesOnly &&
        (!entry.hasIssues || (isAccepted?.call(entry) ?? false))) {
      return false;
    }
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

  /// The entries that pass, in [sort] order.
  List<StatementEntry> apply(
    Iterable<StatementEntry> entries, [
    bool Function(StatementEntry entry)? isAccepted,
  ]) {
    bool open(StatementEntry e) =>
        e.hasIssues && !(isAccepted?.call(e) ?? false);
    final shown = [
      for (final e in entries)
        if (accepts(e, isAccepted)) e,
    ];
    int newest(StatementEntry a, StatementEntry b) =>
        b.lastSeen.compareTo(a.lastSeen);
    return shown..sort(
      (a, b) => switch (sort) {
        StatementSort.impact when open(a) != open(b) => open(a) ? -1 : 1,
        StatementSort.impact => switch (b.impact.compareTo(a.impact)) {
          0 => newest(a, b),
          final c => c,
        },
        StatementSort.newest => newest(a, b),
        StatementSort.mostRuns => switch (b.runs.compareTo(a.runs)) {
          0 => newest(a, b),
          final c => c,
        },
      },
    );
  }
}

/// The tables [entry] reads or writes, or has an issue on.
Set<String> tablesOf(StatementEntry entry) {
  final report = entry.report;
  if (report == null) return const {};
  return {...report.tables, for (final i in report.issues) ?report.tableOf(i)};
}
