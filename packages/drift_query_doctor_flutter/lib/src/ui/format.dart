import 'package:drift_query_doctor/drift_query_doctor.dart';

import '../store.dart';

/// A duration as milliseconds, e.g. `0.4 ms` or `12 ms`.
String formatMs(Duration d) {
  final ms = d.inMicroseconds / 1000;
  return ms < 10 ? '${ms.toStringAsFixed(1)} ms' : '${ms.round()} ms';
}

/// A short name for [kind].
String kindLabel(IssueKind kind) => switch (kind) {
  IssueKind.fullScan => 'Full scan',
  IssueKind.tempBTree => 'Sort without index',
  IssueKind.automaticIndex => 'Automatic index',
};

/// What [kind] means, in one line.
String kindHelp(IssueKind kind) => switch (kind) {
  IssueKind.fullScan =>
    'Every row of the table is read. Fine for tiny tables, slow as it grows.',
  IssueKind.tempBTree =>
    'Results are sorted or grouped in a temporary B-tree on every run, '
        'because no index gives the order.',
  IssueKind.automaticIndex =>
    'sqlite builds a throwaway index on every run because no real one fits.',
};

/// The SQL on one line, with runs of whitespace collapsed.
String oneLine(String sql) => sql.replaceAll(RegExp(r'\s+'), ' ').trim();

/// A call site such as `RecipesDao.byTitle (package:cookbook/dao.dart 12:5)`
/// split into its member, `RecipesDao.byTitle`, and a short file and line,
/// `dao.dart:12`. Null for null or unrecognised input.
({String member, String file})? splitCallSite(String? callSite) {
  if (callSite == null) return null;
  final m = _callSite.firstMatch(callSite);
  if (m == null) return null;
  final file = m.group(2)!.split('/').last;
  final line = m.group(3);
  return (member: m.group(1)!, file: line == null ? file : '$file:$line');
}

final _callSite = RegExp(r'^(.+?) \((\S+)(?: (\d+)(?::\d+)?)?\)$');

/// The list's timing: the typical (median) time of runs after the first,
/// or the first run's time while there is only one.
String typicalLabel(StatementEntry entry) {
  final typical = entry.typicalTime;
  if (typical != null) return 'typ ${formatMs(typical)}';
  final first = entry.firstTime;
  return first == null ? '' : 'first ${formatMs(first)}';
}
