import 'package:drift_query_doctor/drift_query_doctor.dart';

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
