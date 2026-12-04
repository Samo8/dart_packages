import 'dart:convert';
import 'dart:io';

import 'collector.dart';
import 'query_doctor_report.dart';

const _usage = '''
Merges reports written by QueryReportCollector into one report.

Usage: dart run drift_query_doctor:report <dir> [--out FILE]

  <dir>        The collector's directory.
  --out FILE   Write to FILE: JSON if it ends in .json, else Markdown.
               Without it, Markdown is printed.''';

/// Runs the `report` command; returns the exit code.
int runReport(
  List<String> args, {
  StringSink? stdoutSink,
  StringSink? stderrSink,
}) {
  final out = stdoutSink ?? stdout;
  final err = stderrSink ?? stderr;

  String? dir;
  String? outPath;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '-h' || '--help':
        out.writeln(_usage);
        return 0;
      case '--out' || '-o' when i + 1 < args.length:
        outPath = args[++i];
      case final a when !a.startsWith('-') && dir == null:
        dir = a;
      default:
        err.writeln('Unexpected argument: ${args[i]}\n\n$_usage');
        return 64;
    }
  }
  if (dir == null) {
    err.writeln(_usage);
    return 64;
  }
  if (!Directory(dir).existsSync()) {
    err.writeln('No such directory: $dir');
    return 66;
  }

  final report = QueryDoctorReport(
    schema: QueryReportCollector.readSchema(dir),
    reports: QueryReportCollector.readReports(dir),
  );
  final text = outPath != null && outPath.endsWith('.json')
      ? '${const JsonEncoder.withIndent('  ').convert(report.toJson())}\n'
      : report.toMarkdown();

  if (outPath == null) {
    out.write(text);
  } else {
    File(outPath).writeAsStringSync(text);
    out.writeln(
      'Wrote ${report.reports.length} statements with issues to $outPath',
    );
  }
  return 0;
}
