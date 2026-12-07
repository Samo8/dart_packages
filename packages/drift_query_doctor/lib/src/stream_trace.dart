import 'dart:async';

import 'query_doctor.dart';

/// The zone key under which [TracedStream.traced] passes the stack trace of
/// the line that created a stream to the doctor.
final Object streamTraceKey = Object();

/// Gives drift stream queries a call site.
///
/// drift runs a `watch()` query from its stream store: when the stream is
/// listened to, and again after every change to the tables it reads. Those
/// runs have no app frame on the stack, so the doctor cannot say which code
/// made the query. `traced()` remembers the line that created the stream
/// and hands it to the doctor for the first fetch; the doctor keeps it by
/// SQL, so later checks of the same statement get it too.
///
/// ```dart
/// Stream<List<Recipe>> watchRecipes() =>
///     select(recipes).watch().traced();
/// ```
extension TracedStream<T> on Stream<T> {
  /// This stream, remembering where it was created for the doctor. Returns
  /// this stream unchanged until a `QueryDoctor` exists, as in release
  /// builds, so it costs nothing there.
  Stream<T> traced() =>
      QueryDoctor.anyCreated ? _TracedStream(this, StackTrace.current) : this;
}

class _TracedStream<T> extends Stream<T> {
  _TracedStream(this._source, this._created);

  final Stream<T> _source;
  final StackTrace _created;

  @override
  bool get isBroadcast => _source.isBroadcast;

  // drift fetches a stream query when it is listened to, in the listener's
  // zone, so the doctor finds the trace there.
  @override
  StreamSubscription<T> listen(
    void Function(T event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => runZoned(
    () => _source.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    ),
    zoneValues: {streamTraceKey: _created},
  );
}
