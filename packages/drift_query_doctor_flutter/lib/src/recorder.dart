import 'package:drift/drift.dart';

import 'errors.dart';
import 'store.dart';

/// Times every statement the app runs and adds it to an [InspectorStore].
///
/// Wrapped outside the doctor, so the doctor's own `EXPLAIN QUERY PLAN`
/// statements and schema lookups, which run below it, are never recorded.
class RunRecorder extends QueryInterceptor {
  /// A recorder that adds runs to [store].
  RunRecorder(this.store, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// Where runs go.
  final InspectorStore store;

  final DateTime Function() _now;

  static final _explain = RegExp(r'^\s*EXPLAIN\b', caseSensitive: false);

  /// Whether drift's stream store is running the current statement: a
  /// `watch()` query, fetched when listened to and after table changes.
  static bool _fromStreamStore() =>
      StackTrace.current.toString().contains(_streamStore);

  static const _streamStore =
      'package:drift/src/runtime/executor/stream_queries.dart';

  Future<T> _time<T>(
    String sql,
    RunKind kind,
    Future<T> Function() run, {
    int? Function(T result)? rows,
  }) async {
    if (_explain.hasMatch(sql)) return run();
    // Taken before the first await, while the caller is still on the stack.
    final fromStream = kind == RunKind.select && _fromStreamStore();
    final startedAt = _now();
    final watch = Stopwatch()..start();
    try {
      final result = await run();
      _add(
        sql,
        kind,
        startedAt,
        watch.elapsed,
        rows: rows?.call(result),
        fromStream: fromStream,
      );
      return result;
    } on Object catch (e) {
      _add(
        sql,
        kind,
        startedAt,
        watch.elapsed,
        error: describeError(e),
        fromStream: fromStream,
      );
      rethrow;
    }
  }

  void _add(
    String sql,
    RunKind kind,
    DateTime startedAt,
    Duration duration, {
    int? rows,
    String? error,
    bool fromStream = false,
  }) {
    store.addRun(
      QueryRun(
        sql: sql,
        kind: kind,
        startedAt: startedAt,
        duration: duration,
        rows: rows,
        error: error,
        fromStream: fromStream,
      ),
    );
  }

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _time(
    statement,
    RunKind.select,
    () => executor.runSelect(statement, args),
    rows: (r) => r.length,
  );

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _time(
    statement,
    RunKind.insert,
    () => executor.runInsert(statement, args),
  );

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _time(
    statement,
    RunKind.update,
    () => executor.runUpdate(statement, args),
    rows: (n) => n,
  );

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _time(
    statement,
    RunKind.delete,
    () => executor.runDelete(statement, args),
    rows: (n) => n,
  );

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _time(
    statement,
    RunKind.custom,
    () => executor.runCustom(statement, args),
  );

  /// Records one run per statement in the batch. The batch runs as a whole,
  /// so each gets an equal share of its time.
  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) async {
    final startedAt = _now();
    final watch = Stopwatch()..start();
    Object? error;
    try {
      await executor.runBatched(statements);
    } on Object catch (e) {
      error = e;
      rethrow;
    } finally {
      final count = statements.arguments.length;
      final share = count == 0 ? Duration.zero : watch.elapsed ~/ count;
      for (final a in statements.arguments) {
        _add(
          statements.statements[a.statementIndex],
          RunKind.batch,
          startedAt,
          share,
          error: error == null ? null : describeError(error),
        );
      }
    }
  }
}
