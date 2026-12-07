// Marked experimental, but DriftRemoteException is what drift throws for
// errors from another isolate or a web worker.
// ignore: experimental_member_use
import 'package:drift/remote.dart' show DriftRemoteException;
import 'package:sqlite3/common.dart' show SqliteException;

/// What the inspector keeps of a failed run's error: its type, its sqlite
/// result code when it has one, and the first line of its message with
/// quoted text replaced by `'…'`.
///
/// Argument values are never stored, and errors can quote them, e.g.
/// `SqliteException` lists a statement's parameters and constraint
/// messages can name values, so the rest is dropped.
String describeError(Object error) {
  var e = error;
  if (e is DriftRemoteException) e = e.remoteCause;
  if (e is SqliteException) {
    return 'SqliteException(${e.extendedResultCode}): ${_clean(e.message)}';
  }
  // Private types such as `_Exception` print under their public name.
  final type = e.runtimeType.toString().replaceFirst(RegExp('^_'), '');
  final message = e.toString();
  // Most toString()s start with the type already.
  if (message.startsWith('$type: ')) return _clean(message);
  return '$type: ${_clean(message)}';
}

final _quoted = RegExp(r"""'(?:[^']|'')*'|"(?:[^"]|"")*"|`[^`]*`""");

String _clean(String message) {
  final line = message.trim().split('\n').first.trim();
  final clean = line.replaceAll(_quoted, "'…'");
  return clean.length <= 200 ? clean : '${clean.substring(0, 200)}…';
}
