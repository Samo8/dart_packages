import 'dart:convert';

import 'package:drift_query_doctor/drift_query_doctor.dart';

import 'inspector.dart';
import 'store.dart';
import 'ui/format.dart';

/// A report format the inspector can export.
enum ExportFormat {
  /// `query_doctor.md`: summary, schema diagram, issues by table and
  /// suggested indexes. Easy to paste into an issue or give to an agent.
  markdown('query_doctor.md', 'Markdown report'),

  /// `query_doctor.json`: the stable JSON shape with `version`, for tools
  /// and agents.
  json('query_doctor.json', 'JSON report'),

  /// `query_doctor.html`: the self-contained diagram page; open it in a
  /// browser.
  html('query_doctor.html', 'HTML diagram'),

  /// `query_doctor_baseline.json`: the accepted issues, in the format the
  /// CLI's `--baseline` reads.
  baseline('query_doctor_baseline.json', 'Baseline (accepted issues)');

  const ExportFormat(this.fileName, this.label);

  /// The file name passed to `onShare`.
  final String fileName;

  /// The menu label.
  final String label;
}

/// The full report on everything [inspector] recorded, in [format]. Reads
/// the schema first; without one, the report has no diagram.
Future<String> exportReport(
  QueryDoctorInspector inspector,
  ExportFormat format,
) async {
  SchemaMap schema;
  try {
    schema = await inspector.readSchema();
  } on Object {
    schema = const SchemaMap([]);
  }
  final report = inspector.report(schema: schema);
  return switch (format) {
    ExportFormat.markdown => report.toMarkdown(),
    ExportFormat.json => const JsonEncoder.withIndent(
      '  ',
    ).convert(report.toJson()),
    ExportFormat.html => report.toHtml(title: 'Query doctor'),
    ExportFormat.baseline => inspector.baselineJson(),
  };
}

/// One statement as Markdown: issues, call site, SQL, plan, suggested
/// indexes and timings.
String statementMarkdown(
  StatementEntry entry, [
  List<IndexSuggestion> suggestions = const [],
]) {
  final report = entry.report;
  final kinds = <IssueKind>{
    for (final i in report?.issues ?? const <QueryIssue>[]) i.kind,
  };
  final out = StringBuffer()
    ..writeln(
      '## ${kinds.isEmpty ? (report == null ? 'Not checked' : 'No issues') : kinds.map(kindLabel).join(', ')}',
    );
  if (report?.callSite case final site?) {
    out
      ..writeln()
      ..writeln(
        'At `$site`${report!.isStream ? ' (stream)' : ''}'
        '${report.isTestCallSite ? ' (test code)' : ''}',
      );
  } else if (entry.isStream) {
    out
      ..writeln()
      ..writeln('${QueryReport.streamLabel}.');
  }
  out
    ..writeln()
    ..writeln('```sql')
    ..writeln(entry.sql)
    ..writeln('```');
  if (report != null && report.isChecked) {
    out
      ..writeln()
      ..writeln('```text')
      ..writeln(report.planText)
      ..writeln('```');
  }
  if (report != null && report.issues.isNotEmpty) {
    out.writeln();
    for (final i in report.issues) {
      final table = report.tableOf(i);
      out.writeln(
        '- ${kindLabel(i.kind)}${table == null ? '' : ' on `$table`'}: '
        '${kindHelp(i.kind)}',
      );
    }
  }
  if (suggestions.isNotEmpty) {
    out
      ..writeln()
      ..writeln('Suggested indexes:')
      ..writeln()
      ..writeln('```sql');
    for (final s in suggestions) {
      out.writeln(s.lowValue == null ? s.sql : '${s.sql} -- ${s.lowValue}');
    }
    out.writeln('```');
  }
  if (entry.runs > 0) {
    final typical = entry.typicalTime;
    out
      ..writeln()
      ..writeln(
        '${entry.runs} run${entry.runs == 1 ? '' : 's'}'
        '${entry.reruns > 0 ? ' (${entry.reruns} re-runs after table changes)' : ''}'
        '${typical == null ? '' : ', typical ${formatMs(typical)}'}'
        ', first ${formatMs(entry.firstTime ?? Duration.zero)} '
        '(includes plan check)'
        ', max ${formatMs(entry.maxTime)}'
        '${entry.errors > 0 ? ', ${entry.errors} failed' : ''}.',
      );
  }
  return out.toString();
}
