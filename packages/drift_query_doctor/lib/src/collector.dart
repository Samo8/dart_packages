import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart';

import 'query_doctor.dart';
import 'schema_map.dart';

/// Unique per isolate: top-level finals are initialized once per isolate.
final String _isolateId =
    '$pid-${DateTime.now().microsecondsSinceEpoch}-'
    '${Random().nextInt(1 << 32).toRadixString(36)}';

/// Writes [QueryReport]s as JSON lines into [directory], so reports from
/// every test file of a run can be merged afterwards with
/// `dart run drift_query_doctor report <directory>`.
///
/// Each isolate writes its own file: test files run in separate isolates,
/// and appends from several of them to one file can interleave and corrupt
/// a line.
///
/// ```dart
/// final collector = QueryReportCollector('build/query_doctor');
/// final db = AppDb(
///   NativeDatabase.memory().withQueryDoctor(
///     QueryDoctorOptions(onIssue: collector.add),
///   ),
/// );
/// ```
///
/// Reports are appended, so delete [directory] before a run to start fresh.
class QueryReportCollector {
  /// Writes into [directory], creating it if needed.
  ///
  /// With [recordAll], [add] also keeps clean statements, so the report can
  /// show which code reads which tables. Pass [add] as
  /// [QueryDoctorOptions.onQuery] for that.
  QueryReportCollector(String directory, {this.recordAll = false})
    : directory = Directory(directory) {
    this.directory.createSync(recursive: true);
  }

  /// Where this collector and the report command meet.
  final Directory directory;

  /// Whether [add] keeps statements without issues.
  final bool recordAll;

  File get _reports => File('${directory.path}/reports-$_isolateId.jsonl');

  /// Appends [report] as one line. Usable directly as
  /// [QueryDoctorOptions.onIssue], or as [QueryDoctorOptions.onQuery] with
  /// [recordAll].
  void add(QueryReport report) {
    if (report.issues.isEmpty && !recordAll) return;
    _reports.writeAsStringSync(
      '${jsonEncode(report.toJson())}\n',
      mode: FileMode.append,
      flush: true,
    );
  }

  /// Saves the schema of [db], so the merged report can draw it.
  Future<void> addSchema(DatabaseConnectionUser db) async {
    // Its own lookups are never the app's statements.
    final schema = await QueryDoctor.unchecked(() => SchemaMap.read(db));
    // Write then rename, so a reader never sees half a file.
    final tmp = File('${directory.path}/.schema-$_isolateId.json.tmp');
    tmp.writeAsStringSync(jsonEncode(schema.toJson()), flush: true);
    tmp.renameSync('${directory.path}/schema-$_isolateId.json');
  }

  /// All reports in [directory], merged by SQL and sorted by SQL for stable
  /// output. The first report of a statement wins, except that one from app
  /// code replaces one from test code, so a statement is only counted as
  /// test-only when no app code ran it.
  ///
  /// Throws a [FormatException] naming the file and line it cannot read.
  static List<QueryReport> readReports(String directory) {
    final bySql = <String, QueryReport>{};
    for (final file in _files(directory, 'reports-', '.jsonl')) {
      final lines = file.readAsLinesSync();
      for (var n = 0; n < lines.length; n++) {
        final line = lines[n];
        if (line.trim().isEmpty) continue;
        final report = _parse(
          '${file.path}:${n + 1}',
          () => QueryReport.fromJson(jsonDecode(line) as Map<String, Object?>),
        );
        final seen = bySql[report.sql];
        if (seen == null || (seen.isTestCallSite && !report.isTestCallSite)) {
          bySql[report.sql] = report;
        }
      }
    }
    return [for (final sql in bySql.keys.toList()..sort()) bySql[sql]!];
  }

  /// The schemas in [directory] merged by table name, or an empty map if
  /// none was saved. Throws a [FormatException] for a file it cannot read.
  static SchemaMap readSchema(String directory) {
    final tables = <String, SchemaTable>{};
    for (final file in _files(directory, 'schema-', '.json')) {
      final schema = _parse(
        file.path,
        () => SchemaMap.fromJson(
          jsonDecode(file.readAsStringSync()) as Map<String, Object?>,
        ),
      );
      for (final t in schema.tables) {
        tables.putIfAbsent(t.name, () => t);
      }
    }
    return SchemaMap([
      for (final n in tables.keys.toList()..sort()) tables[n]!,
    ]);
  }

  /// Runs [parse], turning any error into a [FormatException] naming
  /// [where], e.g. a truncated line or a file from another tool.
  static T _parse<T>(String where, T Function() parse) {
    try {
      return parse();
    } on Object catch (e) {
      throw FormatException('Bad file $where: $e');
    }
  }

  static List<File> _files(String directory, String prefix, String suffix) {
    final dir = Directory(directory);
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync())
        if (e is File &&
            e.uri.pathSegments.last.startsWith(prefix) &&
            e.path.endsWith(suffix))
          e,
    ]..sort((a, b) => a.path.compareTo(b.path));
  }
}
