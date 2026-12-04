// Not exported: the CLI's internals, documented by its --help.
// ignore_for_file: public_member_api_docs

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';

import '../baseline.dart';
import '../collector.dart';
import '../query_doctor_report.dart';
import 'cli.dart';

/// `report <dir>`: merges what [QueryReportCollector] wrote during a test
/// run, and optionally gates CI on new issues.
class ReportCommand extends Command<int> {
  ReportCommand(this._out, this._err) {
    argParser
      ..addOption(
        'out',
        abbr: 'o',
        help: 'Write the report to this file instead of stdout.',
        valueHelp: 'file',
      )
      ..addOption(
        'format',
        abbr: 'f',
        help:
            'Output format. Default: json if --out ends in .json, html if '
            'it ends in .html, else markdown.',
        allowed: ['markdown', 'json', 'html'],
        allowedHelp: {
          'markdown': 'Summary, Mermaid diagram, issues by table, indexes.',
          'json': 'The same data in a stable shape for tools and agents.',
          'html':
              'One self-contained page: an interactive diagram coloured by '
              'issue, a panel per table, and a Code -> tables view.',
        },
      )
      ..addOption(
        'baseline',
        abbr: 'b',
        help:
            'Issues in this file are known and accepted: they are listed '
            'apart and never fail the run.',
        valueHelp: 'file',
      )
      ..addFlag(
        'update-baseline',
        negatable: false,
        help: 'Write every current issue to --baseline, accepting them all.',
      )
      ..addFlag(
        'include-tests',
        negatable: false,
        help:
            'Count statements run from test code (test/, '
            'integration_test/, *_test.dart). By default they are listed '
            'apart and never flag a table, add a suggestion or fail the run.',
      )
      ..addFlag(
        'fail',
        negatable: false,
        help:
            'Exit with code 1 if there are issues not in the baseline. Use '
            'it as a CI gate.',
      );
    addFilterOptions();
    addLinkOption();
  }

  final StringSink _out;
  final StringSink _err;

  @override
  String get name => 'report';

  @override
  String get description =>
      'Merge the reports a QueryReportCollector wrote during a test run.';

  @override
  String get invocation => '${runner!.executableName} $name <dir> [options]';

  @override
  int run() {
    final dir = positional(0, 'dir');
    expectPositionals(1);
    final args = argResults!;
    if (!Directory(dir).existsSync()) {
      throw CliError(
        ExitCode.noInput,
        'No such directory: $dir. Did the tests run with a '
        'QueryReportCollector pointing at it?',
      );
    }

    final reports = [
      for (final r in QueryReportCollector.readReports(dir))
        r.withIssues(r.issues.where(keeps).toList()),
    ];

    final baselinePath = args.option('baseline');
    Baseline? baseline;
    if (args.flag('update-baseline')) {
      if (baselinePath == null) {
        throw UsageException('--update-baseline needs --baseline.', usage);
      }
      baseline = Baseline.fromReports(reports);
      File(baselinePath)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          '${const JsonEncoder.withIndent('  ').convert(baseline.toJson())}\n',
        );
      _err.writeln(
        'Wrote ${baseline.entries.length} accepted issues to $baselinePath',
      );
    } else if (baselinePath != null) {
      baseline = _readBaseline(baselinePath);
    }

    final report = QueryDoctorReport(
      schema: QueryReportCollector.readSchema(dir),
      reports: reports,
      links: links,
      baseline: baseline,
      includeTests: args.flag('include-tests'),
      allowTables: allowTables,
    );

    final outPath = args.option('out');
    final format =
        args.option('format') ??
        switch (outPath) {
          final p? when p.endsWith('.json') => 'json',
          final p? when p.endsWith('.html') || p.endsWith('.htm') => 'html',
          _ => 'markdown',
        };
    final String text;
    try {
      text = switch (format) {
        'json' =>
          '${const JsonEncoder.withIndent('  ').convert(report.toJson())}\n',
        'html' => report.toHtml(),
        _ => report.toMarkdown(),
      };
    } on ArgumentError catch (e) {
      throw CliError(
        ExitCode.data,
        'Bad --link: ${e.invalidValue} (${e.message})',
      );
    }
    emit(text, _out, outPath: outPath);

    final news = report.newReports.length;
    final known = report.knownReports.length;
    final tests = report.testReports.where((r) => r.issues.isNotEmpty).length;
    _err.writeln(
      [
        'drift_query_doctor: $news new statement${news == 1 ? '' : 's'} with '
            'issues',
        if (baseline != null) ', $known known',
        if (tests > 0) ', $tests from test code only (not counted)',
        if (outPath != null) '. Wrote $outPath',
        '.',
      ].join(),
    );
    if (args.flag('fail') && report.hasNewIssues) {
      _err.writeln(
        'Failing: fix the new issues, or accept them with '
        '--baseline FILE --update-baseline.',
      );
      return ExitCode.issues;
    }
    return ExitCode.ok;
  }

  Baseline _readBaseline(String path) {
    final file = File(path);
    if (!file.existsSync()) {
      throw CliError(
        ExitCode.noInput,
        'No such baseline: $path. Create it with --update-baseline.',
      );
    }
    try {
      return Baseline.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, Object?>,
      );
    } on Object catch (e) {
      throw CliError(ExitCode.data, 'Bad baseline $path: $e');
    }
  }
}
