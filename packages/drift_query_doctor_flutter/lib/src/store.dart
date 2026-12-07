import 'dart:async';
import 'dart:collection';

import 'package:drift_query_doctor/drift_query_doctor.dart';

/// What kind of call ran a statement.
enum RunKind {
  /// A `SELECT`, through `runSelect`.
  select,

  /// An `INSERT`, through `runInsert`.
  insert,

  /// An `UPDATE`, through `runUpdate`.
  update,

  /// A `DELETE`, through `runDelete`.
  delete,

  /// A statement inside `db.batch`.
  batch,

  /// Anything else, e.g. `customStatement`.
  custom,
}

/// One run of a statement: when, how long, and what came back.
class QueryRun {
  /// A run of [sql] that started at [startedAt] and took [duration].
  const QueryRun({
    required this.sql,
    required this.kind,
    required this.startedAt,
    required this.duration,
    this.rows,
    this.error,
    this.fromStream = false,
  });

  /// The statement as drift sent it, with `?` placeholders.
  final String sql;

  /// Which call ran it.
  final RunKind kind;

  /// When it started.
  final DateTime startedAt;

  /// How long it took, including the doctor's check on a first run.
  final Duration duration;

  /// Rows returned by a `SELECT`, or rows changed by an `UPDATE` or
  /// `DELETE`. Null when not known.
  final int? rows;

  /// The error it failed with, or null when it succeeded: its type, sqlite
  /// result code and the first line of its message, with quoted text
  /// replaced by `'…'`. Never the statement's argument values.
  final String? error;

  /// Whether drift's stream store ran it, for a `watch()` stream: when the
  /// stream was listened to, or again after a table changed.
  final bool fromStream;
}

/// Everything known about one distinct statement.
class StatementEntry {
  /// An entry for [sql].
  const StatementEntry({
    required this.sql,
    required this.lastSeen,
    this.report,
    this.runs = 0,
    this.totalTime = Duration.zero,
    this.maxTime = Duration.zero,
    this.errors = 0,
    this.firstTime,
    this.laterTimes = const [],
    this.maxIsFirst = false,
    this.streamRuns = 0,
    this.reruns = 0,
  });

  /// How many later run times [laterTimes] keeps.
  static const keptTimes = 100;

  /// The statement as drift sent it, with `?` placeholders.
  final String sql;

  /// The doctor's report, once the statement has been checked: its plan,
  /// issues, tables and call site. Null until then, and for statements the
  /// doctor skips.
  final QueryReport? report;

  /// How many times it ran.
  final int runs;

  /// The time of all its runs together.
  final Duration totalTime;

  /// Its slowest run.
  final Duration maxTime;

  /// How many of its runs failed.
  final int errors;

  /// The time of its first run. That run also paid for the doctor's
  /// `EXPLAIN QUERY PLAN`, so it is usually slower than the rest.
  final Duration? firstTime;

  /// The times of the runs after the first, oldest first: the last
  /// [keptTimes] of them.
  final List<Duration> laterTimes;

  /// Whether [maxTime] is the first run's, which includes the plan check.
  final bool maxIsFirst;

  /// How many runs drift's stream store made, for `watch()` streams.
  final int streamRuns;

  /// How many of [streamRuns] came after the statement's first run: drift
  /// running it again after table changes (or for another listener).
  final int reruns;

  /// Whether it is a stream query: the doctor says so, or drift's stream
  /// store ran it.
  bool get isStream => (report?.isStream ?? false) || streamRuns > 0;

  /// The median time of the runs after the first: what a run typically
  /// costs. Null until the statement ran twice.
  Duration? get typicalTime {
    if (laterTimes.isEmpty) return null;
    final sorted = [...laterTimes]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) ~/ 2;
  }

  /// Runs × [typicalTime] (or the first run's time before a second run):
  /// how much time the statement costs the app.
  Duration get impact => (typicalTime ?? firstTime ?? Duration.zero) * runs;

  /// When it last ran or was reported.
  final DateTime lastSeen;

  /// Whether the doctor found issues in it.
  bool get hasIssues => report?.issues.isNotEmpty ?? false;

  /// Whether only test code ran it so far; see
  /// [QueryReport.isTestCallSite].
  bool get isTest => report?.isTestCallSite ?? false;

  /// The average time of a run, or zero before the first run.
  Duration get averageTime => runs == 0 ? Duration.zero : totalTime ~/ runs;

  StatementEntry _withRun(QueryRun run) {
    final end = run.startedAt.add(run.duration);
    final first = runs == 0;
    final later = first
        ? laterTimes
        : [
            ...laterTimes.skip(
              laterTimes.length >= keptTimes
                  ? laterTimes.length - keptTimes + 1
                  : 0,
            ),
            run.duration,
          ];
    final newMax = first || run.duration > maxTime;
    return StatementEntry(
      sql: sql,
      report: report,
      runs: runs + 1,
      totalTime: totalTime + run.duration,
      maxTime: newMax ? run.duration : maxTime,
      errors: errors + (run.error == null ? 0 : 1),
      lastSeen: end.isAfter(lastSeen) ? end : lastSeen,
      firstTime: first ? run.duration : firstTime,
      laterTimes: later,
      maxIsFirst: newMax ? first : maxIsFirst,
      streamRuns: streamRuns + (run.fromStream ? 1 : 0),
      reruns: reruns + (run.fromStream && !first ? 1 : 0),
    );
  }

  StatementEntry _withReport(QueryReport report, DateTime now) =>
      StatementEntry(
        sql: sql,
        report: report,
        runs: runs,
        totalTime: totalTime,
        maxTime: maxTime,
        errors: errors,
        lastSeen: now.isAfter(lastSeen) ? now : lastSeen,
        firstTime: firstTime,
        laterTimes: laterTimes,
        maxIsFirst: maxIsFirst,
        streamRuns: streamRuns,
        reruns: reruns,
      );
}

/// Keeps what the inspector shows, in memory and within caps, and tells
/// listeners when it changes.
///
/// Pure Dart: the recorder and the doctor's callbacks feed it, and the UI
/// reads [statements] and [runs] after each [changes] event.
class InspectorStore {
  /// A store holding at most [maxRuns] runs and [maxStatements] distinct
  /// statements. [changes] fires at most once per [throttle]. [now] is the
  /// clock, for tests.
  InspectorStore({
    this.maxRuns = 500,
    this.maxStatements = 1000,
    this.throttle = const Duration(milliseconds: 16),
    DateTime Function()? now,
  }) : assert(maxRuns > 0),
       assert(maxStatements > 0),
       _now = now ?? DateTime.now;

  /// How many runs [runs] keeps; older ones are dropped first.
  final int maxRuns;

  /// How many distinct statements [statements] keeps. Past it, the one
  /// seen longest ago without issues is dropped first, then the one seen
  /// longest ago.
  final int maxStatements;

  /// The shortest time between two [changes] events.
  final Duration throttle;

  final DateTime Function() _now;
  final _statements = <String, StatementEntry>{};
  final _runs = Queue<QueryRun>();
  final _changes = StreamController<void>.broadcast();
  Timer? _pending;

  /// Called by [clear], e.g. to make the doctor check every statement
  /// again with `QueryDoctor.reset`.
  void Function()? onClear;

  /// Fires after the store changes, at most once per [throttle].
  Stream<void> get changes => _changes.stream;

  /// Distinct statements: those with issues first, then the most recently
  /// seen.
  List<StatementEntry> get statements =>
      _statements.values.toList()..sort((a, b) {
        if (a.hasIssues != b.hasIssues) return a.hasIssues ? -1 : 1;
        return b.lastSeen.compareTo(a.lastSeen);
      });

  /// The entry for [sql], or null.
  StatementEntry? operator [](String sql) => _statements[sql];

  /// The last [maxRuns] runs, newest first.
  List<QueryRun> get runs => _runs.toList().reversed.toList();

  /// How many statements app code ran that have issues: the badge count.
  int get issueCount => _statements.values
      .where((e) => e.hasIssues && !e.isTest && !isAccepted(e))
      .length;

  /// Issues accepted for this session, or loaded from a baseline file that
  /// the CLI's `--baseline` also reads. Accepted statements are hidden from
  /// "Issues only", left out of the badge and reported as known.
  /// [clear] keeps them.
  Baseline get baseline => _baseline;
  set baseline(Baseline value) {
    _baseline = value;
    _changed();
  }

  Baseline _baseline = const Baseline({});

  /// Whether every issue of [entry] is in [baseline]. False without
  /// issues.
  bool isAccepted(StatementEntry entry) {
    final report = entry.report;
    return report != null &&
        report.issues.isNotEmpty &&
        report.issues.every((i) => _baseline.accepts(report.sql, i));
  }

  /// Adds the issues of statement [sql] to [baseline].
  void accept(String sql) {
    final report = _statements[sql]?.report;
    if (report == null || report.issues.isEmpty) return;
    baseline = Baseline({
      ..._baseline.entries,
      ...Baseline.fromReports([report]).entries,
    });
  }

  /// Removes the issues of statement [sql] from [baseline].
  void unaccept(String sql) {
    final report = _statements[sql]?.report;
    if (report == null) return;
    final drop = Baseline.fromReports([report]).entries;
    baseline = Baseline({
      for (final e in _baseline.entries)
        if (!drop.contains(e)) e,
    });
  }

  /// Records one run of a statement.
  void addRun(QueryRun run) {
    _runs.addLast(run);
    while (_runs.length > maxRuns) {
      _runs.removeFirst();
    }
    final entry = _statements[run.sql];
    _put(
      (entry ?? StatementEntry(sql: run.sql, lastSeen: run.startedAt))._withRun(
        run,
      ),
    );
  }

  /// Records the doctor's report on a statement, from
  /// `QueryDoctorOptions.onQuery` or `onIssue`. A report from app code
  /// replaces one from test code, never the other way round.
  void addReport(QueryReport report) {
    final entry = _statements[report.sql];
    final old = entry?.report;
    if (old != null && !old.isTestCallSite && report.isTestCallSite) return;
    final now = _now();
    _put(
      (entry ?? StatementEntry(sql: report.sql, lastSeen: now))._withReport(
        report,
        now,
      ),
    );
  }

  /// A report on the recorded statements, for the table views and export.
  /// Test call sites are listed apart unless [includeTests]; accepted
  /// issues ([baseline]) are known, not new.
  QueryDoctorReport report({
    SchemaMap schema = const SchemaMap([]),
    bool includeTests = false,
    Set<String> allowTables = const {},
  }) => QueryDoctorReport(
    schema: schema,
    reports: [for (final e in statements) ?e.report],
    includeTests: includeTests,
    allowTables: allowTables,
    // Accepted issues are known; with none, every issue is new.
    baseline: _baseline.entries.isEmpty ? null : _baseline,
  );

  /// Forgets every statement and run, and calls [onClear].
  void clear() {
    _statements.clear();
    _runs.clear();
    onClear?.call();
    _changed();
  }

  /// Stops [changes]; the store records nothing visible after this.
  Future<void> dispose() {
    _pending?.cancel();
    _pending = null;
    return _changes.close();
  }

  void _put(StatementEntry entry) {
    _statements[entry.sql] = entry;
    if (_statements.length > maxStatements) _evict();
    _changed();
  }

  void _evict() {
    StatementEntry? oldest(bool Function(StatementEntry) test) {
      StatementEntry? found;
      for (final e in _statements.values) {
        if (test(e) && (found == null || e.lastSeen.isBefore(found.lastSeen))) {
          found = e;
        }
      }
      return found;
    }

    while (_statements.length > maxStatements) {
      final drop = oldest((e) => !e.hasIssues) ?? oldest((_) => true)!;
      _statements.remove(drop.sql);
    }
  }

  void _changed() {
    if (_changes.isClosed || _pending != null) return;
    _pending = Timer(throttle, () {
      _pending = null;
      if (!_changes.isClosed) _changes.add(null);
    });
  }
}
