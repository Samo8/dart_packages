import 'dart:async';

import 'package:drift/drift.dart';
import 'package:stack_trace/stack_trace.dart';

import 'call_site.dart';
import 'plan_analyzer.dart';
import 'stream_trace.dart';

/// Settings for [QueryDoctor].
class QueryDoctorOptions {
  /// Options with every check on and nothing allowed by default.
  const QueryDoctorOptions({
    this.checks = const {
      IssueKind.fullScan,
      IssueKind.tempBTree,
      IssueKind.automaticIndex,
    },
    this.allowTables = const {},
    this.checkWrites = true,
    this.callSitePackage,
    this.skipFrames = const [],
    this.onIssue,
    this.onQuery,
  });

  /// Which kinds of issue are reported.
  final Set<IssueKind> checks;

  /// Small lookup tables that may be scanned freely.
  final Set<String> allowTables;

  /// Whether `UPDATE` and `DELETE` statements are explained too. Their
  /// `WHERE` clauses can scan just like a `SELECT`.
  final bool checkWrites;

  /// The app's package name, e.g. `my_app`. When set, the call site is the
  /// first stack frame from this package, so a query made inside a shared
  /// helper still points at the app code that asked for it.
  final String? callSitePackage;

  /// Stack frames whose location contains any of these are never the call
  /// site, e.g. `'test/helpers/database/'` for a helper that only opens the
  /// database. Frames of drift, this package and the test frameworks are
  /// always skipped.
  final List<String> skipFrames;

  /// Called once per distinct SQL statement that has issues. Defaults to
  /// printing [QueryReport.toString].
  ///
  /// A statement first run from test code is reported again the first time
  /// app code runs it, so reports credit the app. An error thrown here does
  /// not stop the query: it goes to the current zone's error handler.
  final void Function(QueryReport report)? onIssue;

  /// Called once per distinct SQL statement, clean or not, after [onIssue],
  /// and again like [onIssue] when app code first runs a statement only
  /// test code ran before.
  /// A clean statement has empty [QueryReport.issues]. Use it to record
  /// which code reads which tables, e.g. with a `QueryReportCollector`
  /// made with `recordAll: true`.
  ///
  /// `INSERT` statements are passed here too, without a plan (there is
  /// nothing to explain), with the table they write; see
  /// [QueryReport.isWrite].
  final void Function(QueryReport report)? onQuery;

  /// A copy with the given fields replaced. A callback cannot be reset to
  /// null this way; build new options for that.
  QueryDoctorOptions copyWith({
    Set<IssueKind>? checks,
    Set<String>? allowTables,
    bool? checkWrites,
    String? callSitePackage,
    List<String>? skipFrames,
    void Function(QueryReport report)? onIssue,
    void Function(QueryReport report)? onQuery,
  }) => QueryDoctorOptions(
    checks: checks ?? this.checks,
    allowTables: allowTables ?? this.allowTables,
    checkWrites: checkWrites ?? this.checkWrites,
    callSitePackage: callSitePackage ?? this.callSitePackage,
    skipFrames: skipFrames ?? this.skipFrames,
    onIssue: onIssue ?? this.onIssue,
    onQuery: onQuery ?? this.onQuery,
  );
}

/// The issues found in one SQL statement, with its plan and call site.
class QueryReport {
  /// A report for one statement.
  const QueryReport({
    required this.sql,
    required this.plan,
    required this.issues,
    this.callSite,
    this.tables = const [],
    this.isStream = false,
  });

  /// What reports, the Markdown page, the HTML page and the in-app viewer
  /// show for a stream query without a [callSite].
  static const streamLabel =
      'Stream query (drift re-runs it after table changes)';

  /// Reads a report back from [toJson], e.g. from a collector's file.
  factory QueryReport.fromJson(Map<String, Object?> json) => QueryReport(
    sql: json['sql']! as String,
    callSite: json['callSite'] as String?,
    issues: [
      for (final i in (json['issues']! as List).cast<Map<String, Object?>>())
        QueryIssue(
          kind: IssueKind.values.byName(i['kind']! as String),
          table: i['table'] as String?,
          detail: i['detail']! as String,
        ),
    ],
    plan: [
      for (final r in (json['plan']! as List).cast<Map<String, Object?>>())
        PlanRow.fromMap(r),
    ],
    tables: [...?(json['tables'] as List?)?.cast<String>()],
    isStream: json['callSiteKind'] == 'stream',
  );

  /// The statement as drift sent it, with `?` placeholders.
  final String sql;

  /// Its `EXPLAIN QUERY PLAN` rows.
  final List<PlanRow> plan;

  /// What is wrong with the plan. Empty for a clean statement, which only
  /// [QueryDoctorOptions.onQuery] sees.
  final List<QueryIssue> issues;

  /// The user tables the statement reads, sorted. Empty in reports written
  /// before this field existed.
  final List<String> tables;

  /// The first stack frame outside drift and this package, if found. For a
  /// stream query, the line that created the stream when it was made with
  /// [TracedStream.traced], and usually null otherwise; see [isStream].
  final String? callSite;

  /// Whether drift ran the statement for a stream (`watch()`), which it
  /// runs again after every change to the tables it reads. Such runs come
  /// from drift's stream store, not from app code, so they have no call
  /// site unless the stream was made with [TracedStream.traced].
  final bool isStream;

  /// How the call site was found: `stream` for [isStream], `test` or `app`
  /// for a [callSite] in test or app code, or null when there is none.
  String? get callSiteKind => isStream
      ? 'stream'
      : callSite == null
      ? null
      : isTestCallSite
      ? 'test'
      : 'app';

  /// [callSite], or [streamLabel] for a stream query without one, or null.
  String? get callSiteLabel => callSite ?? (isStream ? streamLabel : null);

  /// The report as JSON; read it back with [QueryReport.fromJson].
  Map<String, Object?> toJson() => {
    'sql': sql,
    'callSite': callSite,
    'callSiteKind': callSiteKind,
    'tables': tables,
    'issues': [
      for (final i in issues)
        {'kind': i.kind.name, 'table': i.table, 'detail': i.detail},
    ],
    'plan': [
      for (final r in plan)
        {'id': r.id, 'parent': r.parent, 'detail': r.detail},
    ],
  };

  /// A copy holding only the issues that pass [test], or null if none do.
  QueryReport? where(bool Function(QueryIssue issue) test) {
    final kept = issues.where(test).toList();
    if (kept.isEmpty) return null;
    return kept.length == issues.length ? this : withIssues(kept);
  }

  /// A copy with [issues] replaced; an empty list makes it a clean statement.
  QueryReport withIssues(List<QueryIssue> issues) => QueryReport(
    sql: sql,
    plan: plan,
    issues: issues,
    callSite: callSite,
    tables: tables,
    isStream: isStream,
  );

  /// The Dart file in [callSite], e.g. `package:app/dao.dart` or
  /// `test/dao_test.dart`, or null.
  String? get callSiteFile =>
      callSite == null ? null : _file.firstMatch(callSite!)?.group(1);

  static final _file = RegExp(r'\(([^ ()]+\.dart)');

  /// Whether the call site is test code: under `test/` or
  /// `integration_test/`, or a `*_test.dart` file. Reports count app call
  /// sites first, so a scan only a test helper makes does not flag a table.
  bool get isTestCallSite => isTestCall(callSite);

  /// Whether [callSite] is in test code; see [isTestCallSite].
  static bool isTestCall(String? callSite) {
    final file = callSite == null ? null : _file.firstMatch(callSite)?.group(1);
    return file != null && isTestFile(file);
  }

  /// The table [issue] is on. A temp B-tree names no table: it belongs to
  /// the statement's table when the statement reads exactly one, and to
  /// none otherwise. Reports, JSON and the HTML page all count it this way.
  String? tableOf(QueryIssue issue) =>
      issue.table ?? (tables.length == 1 ? tables.single : null);

  /// Whether the statement writes: `INSERT`, `REPLACE`, `UPDATE`, `DELETE`.
  bool get isWrite => _write.hasMatch(sql);

  /// Whether the statement was explained: everything but an `INSERT`.
  bool get isChecked => plan.isNotEmpty;

  static final _write = RegExp(
    r'^\s*(?:WITH\b.*?\)\s*)?(?:INSERT|REPLACE|UPDATE|DELETE)\b',
    caseSensitive: false,
    dotAll: true,
  );

  /// The plan as an indented tree, one row per line.
  String get planText {
    final depth = <int, int>{0: -1};
    return [
      for (final r in plan)
        '${'  ' * (depth[r.id] = (depth[r.parent] ?? -1) + 1)}${r.detail}',
    ].join('\n');
  }

  @override
  String toString() {
    final kinds = {
      for (final i in issues)
        i.table == null ? i.kind.name : '${i.kind.name} on ${i.table}',
    };
    return [
      '[drift_query_doctor] ${kinds.join(', ')}',
      '  SQL: $sql',
      '  Plan:',
      for (final line in planText.split('\n')) '    $line',
      if (callSiteLabel case final at?)
        '  At: $at${isStream && callSite != null ? ' (stream)' : ''}',
    ].join('\n');
  }
}

/// A [QueryInterceptor] that explains each distinct SQL statement once and
/// reports full scans, temp B-tree sorts and automatic indexes.
///
/// Attach it for the whole app with [QueryDoctorExecutor.withQueryDoctor],
/// or for one block with `db.runWithInterceptor`. It does nothing on
/// non-sqlite dialects.
class QueryDoctor extends QueryInterceptor {
  /// A doctor with [options].
  QueryDoctor([this.options = const QueryDoctorOptions()]) {
    _anyCreated = true;
  }

  /// What to check and where issues go.
  final QueryDoctorOptions options;

  /// Statements already checked: true once app code ran them, false while
  /// only test code did.
  final _seen = <String, bool>{};
  final _reports = <QueryReport>[];

  /// Where stream queries were created, by SQL, from [TracedStream.traced].
  /// Kept by [reset]: the code that creates a stream does not change.
  final _streamSites = <String, String>{};

  /// Whether a doctor was ever made in this isolate: [TracedStream.traced]
  /// does nothing until then.
  static bool get anyCreated => _anyCreated;
  static bool _anyCreated = false;

  /// Reports for every statement with issues seen so far, in order.
  List<QueryReport> get reports => List.unmodifiable(_reports);

  /// Forgets seen statements and reports, so each is checked again.
  void reset() {
    _seen.clear();
    _reports.clear();
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _checkThen(
    executor,
    statement,
    args,
    () => executor.runSelect(statement, args),
  );

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => options.checkWrites
      ? _checkThen(
          executor,
          statement,
          args,
          () => executor.runUpdate(statement, args),
        )
      : executor.runUpdate(statement, args);

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    _recordInsert(executor, statement, StackTrace.current);
    return executor.runInsert(statement, args);
  }

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) {
    final trace = StackTrace.current;
    final checks = <Future<void>>[];
    final done = <int>{};
    for (final a in statements.arguments) {
      if (!done.add(a.statementIndex)) continue;
      final sql = statements.statements[a.statementIndex];
      if (_insertOrReplace.hasMatch(sql)) {
        _recordInsert(executor, sql, trace);
      } else if (options.checkWrites || !QueryReport._write.hasMatch(sql)) {
        final check = _startCheck(executor, sql, a.arguments, trace);
        if (check != null) checks.add(check);
      }
    }
    return Future.wait(checks).then((_) => executor.runBatched(statements));
  }

  /// Records an `INSERT` for [QueryDoctorOptions.onQuery]: nothing to
  /// explain, only which table code writes.
  void _recordInsert(QueryExecutor executor, String sql, StackTrace trace) {
    final onQuery = options.onQuery;
    if (onQuery == null) return;
    final callSite = _callSiteToCheck(executor, sql, trace);
    if (callSite == null) return;
    _notify(
      onQuery,
      QueryReport(
        sql: sql,
        plan: const [],
        issues: const [],
        tables: [?insertTable(sql)],
        callSite: callSite.value,
      ),
    );
  }

  static final _insertOrReplace = RegExp(
    r'^\s*(?:INSERT|REPLACE)\b',
    caseSensitive: false,
  );

  /// The table an `INSERT` writes, e.g. `items` for
  /// `INSERT OR REPLACE INTO "items" ...`.
  static String? insertTable(String sql) {
    final m = _insert.firstMatch(sql);
    if (m == null) return null;
    final name = m.group(1)!;
    return name.startsWith('"')
        ? name.substring(1, name.length - 1).replaceAll('""', '"')
        : name;
  }

  static final _insert = RegExp(
    r'\b(?:INSERT|REPLACE)\b(?:\s+OR\s+\w+)?\s+INTO\s+("(?:[^"]|"")+"|\w+)',
    caseSensitive: false,
  );

  static final _ignoreKey = Object();

  bool get _ignored => Zone.current[_ignoreKey] == true;

  /// Runs [body] without checking or recording its statements, e.g. the
  /// schema lookups of `QueryReportCollector.addSchema`.
  static Future<T> unchecked<T>(Future<T> Function() body) =>
      runZoned(body, zoneValues: {_ignoreKey: true});

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => options.checkWrites
      ? _checkThen(
          executor,
          statement,
          args,
          () => executor.runDelete(statement, args),
        )
      : executor.runDelete(statement, args);

  /// Checks [sql] the first time it is seen, then runs it.
  ///
  /// Not `async` on purpose: inside an async function the VM reports the
  /// awaiter chain instead of the callers, which ends in drift and loses the
  /// app's frames. Capturing the trace synchronously keeps them.
  Future<T> _checkThen<T>(
    QueryExecutor executor,
    String sql,
    List<Object?> args,
    Future<T> Function() run,
  ) {
    final check = _startCheck(executor, sql, args, StackTrace.current);
    return check == null ? run() : check.then((_) => run());
  }

  /// Starts checking [sql] if it needs it, or returns null.
  Future<void>? _startCheck(
    QueryExecutor executor,
    String sql,
    List<Object?> args,
    StackTrace trace,
  ) {
    final callSite = _callSiteToCheck(executor, sql, trace);
    return callSite == null
        ? null
        : _check(executor, sql, args, callSite.value, stream: callSite.stream);
  }

  /// The call site of [sql] when it should be checked now, or null when not:
  /// not sqlite, ignored, or seen before. A statement only test code ran is
  /// checked again the first time app code runs it.
  ///
  /// [trace] is taken synchronously by the caller: under Chain.capture (as
  /// in flutter_test) it becomes the whole async chain; elsewhere it is the
  /// plain VM trace.
  ({String? value, bool stream})? _callSiteToCheck(
    QueryExecutor executor,
    String sql,
    StackTrace trace,
  ) {
    if (executor.dialect != SqlDialect.sqlite ||
        // Another doctor's EXPLAIN, when two are stacked.
        _explain.hasMatch(sql) ||
        _ignored) {
      return null;
    }
    final fromApp = _seen[sql];
    if (fromApp == true) return null;
    final chain = Chain.forTrace(trace);
    var callSite = _callSite(
      chain,
      options.callSitePackage,
      options.skipFrames,
    );
    final created = Zone.current[streamTraceKey];
    final stream = _fromStreamStore(chain, options.skipFrames);
    if (stream) {
      // drift's stream store ran it: use where the stream was created.
      callSite = created is StackTrace
          ? _callSite(
              Chain.forTrace(created),
              options.callSitePackage,
              options.skipFrames,
            )
          : _streamSites[sql];
    }
    if (stream && callSite != null) _streamSites[sql] = callSite;
    final app = !QueryReport.isTestCall(callSite);
    if (fromApp == false && !app) return null;
    _seen[sql] = app;
    return (value: callSite, stream: stream);
  }

  /// Whether drift's stream store ran the statement: a `watch()` query,
  /// fetched when listened to and again after table changes.
  ///
  /// The store's frame must come before any app frame. A query that a
  /// stream's listener runs has the listener's frame first, and is not itself
  /// a stream query. App frames after the store's, which async stack chains
  /// add, show what last changed a table, not where the stream came from.
  static bool _fromStreamStore(Chain chain, List<String> skipFrames) {
    for (final trace in chain.traces) {
      for (final f in trace.frames) {
        if (f.isCore || skipFrames.any((s) => f.location.contains(s))) {
          continue;
        }
        if (f.package == 'drift' &&
            f.library.endsWith('src/runtime/executor/stream_queries.dart')) {
          return true;
        }
        if (!_skipPackages.contains(f.package)) return false;
      }
    }
    return false;
  }

  /// Calls [callback], sending an error it throws to the zone instead of
  /// failing the app's query.
  static void _notify(void Function(QueryReport) callback, QueryReport report) {
    try {
      callback(report);
    } on Object catch (e, s) {
      Zone.current.handleUncaughtError(e, s);
    }
  }

  Future<void> _check(
    QueryExecutor executor,
    String sql,
    List<Object?> args,
    String? callSite, {
    bool stream = false,
  }) async {
    final List<PlanRow> plan;
    try {
      plan = [
        for (final row in await executor.runSelect(
          'EXPLAIN QUERY PLAN $sql',
          args,
        ))
          PlanRow.fromMap(row),
      ];
    } on Object {
      // Some statements cannot be explained; the real query will still run
      // and surface its own errors.
      return;
    }

    final onQuery = options.onQuery;
    var issues = _analyzer(null).analyze(plan, sql: sql);
    if (issues.isEmpty && onQuery == null) return;
    // Only now pay for the schema lookup, to drop CTEs, views and aliases
    // the SQL parsing missed.
    final analyzer = _analyzer(await _tables(executor));
    issues = analyzer.analyze(plan, sql: sql);

    final report = QueryReport(
      sql: sql,
      plan: plan,
      issues: issues,
      callSite: callSite,
      tables: analyzer.tablesRead(plan, sql: sql).toList()..sort(),
      isStream: stream,
    );
    if (issues.isNotEmpty) {
      _reports.add(report);
      _notify(options.onIssue ?? print, report);
    }
    if (onQuery != null) _notify(onQuery, report);
  }

  PlanAnalyzer _analyzer(Set<String>? knownTables) => _FilteredAnalyzer(
    checks: options.checks,
    allowTables: options.allowTables,
    knownTables: knownTables,
  );

  static final _explain = RegExp(r'^\s*EXPLAIN\b', caseSensitive: false);

  static Future<Set<String>> _tables(QueryExecutor executor) async {
    final rows = await executor.runSelect(
      "SELECT name FROM sqlite_schema WHERE type = 'table' "
      "UNION SELECT name FROM sqlite_temp_schema WHERE type = 'table'",
      const [],
    );
    return {for (final r in rows) r['name']! as String};
  }

  /// Packages whose frames are never the call site: drift, this package,
  /// and the test frameworks that wrap every test body.
  static const _skipPackages = {
    'drift',
    'drift_query_doctor',
    'stack_trace',
    'matcher',
    'test',
    'test_api',
    'test_core',
    'flutter_test',
  };

  static String? _callSite(
    Chain chain,
    String? preferPackage,
    List<String> skipFrames,
  ) {
    final frames = [
      for (final trace in chain.traces)
        for (final frame in trace.frames)
          if (!frame.isCore &&
              !skipFrames.any((s) => frame.location.contains(s)))
            frame,
    ];
    Frame? pick(bool Function(Frame) test) {
      for (final f in frames) {
        if (test(f)) return f;
      }
      return null;
    }

    final frame =
        (preferPackage == null
            ? null
            : pick((f) => f.package == preferPackage)) ??
        pick((f) => !_skipPackages.contains(f.package));
    return frame == null ? null : '${frame.member} (${frame.location})';
  }
}

/// A [PlanAnalyzer] that only keeps the issue kinds in [checks].
class _FilteredAnalyzer extends PlanAnalyzer {
  const _FilteredAnalyzer({
    required this.checks,
    super.allowTables,
    super.knownTables,
  });

  final Set<IssueKind> checks;

  @override
  List<QueryIssue> analyze(List<PlanRow> rows, {String? sql}) => [
    for (final i in super.analyze(rows, sql: sql))
      if (checks.contains(i.kind)) i,
  ];
}

/// Whether the doctor runs: true when asserts are on, as in debug builds and
/// `dart test`, and false in release and profile builds, where
/// [QueryDoctorExecutor.withQueryDoctor] returns the executor unchanged.
/// Packages built on the doctor use it to follow the same rule.
bool get queryDoctorEnabled {
  var enabled = false;
  assert(enabled = true);
  return enabled;
}

/// Attaches a [QueryDoctor] to an executor.
extension QueryDoctorExecutor on QueryExecutor {
  /// Returns this executor wrapped with a [QueryDoctor], or this executor
  /// unchanged when asserts are off (release and profile builds).
  ///
  /// ```dart
  /// MyDatabase(NativeDatabase.memory().withQueryDoctor());
  /// ```
  QueryExecutor withQueryDoctor([
    QueryDoctorOptions options = const QueryDoctorOptions(),
  ]) => queryDoctorEnabled ? interceptWith(QueryDoctor(options)) : this;
}
