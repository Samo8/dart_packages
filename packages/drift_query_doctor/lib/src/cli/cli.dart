// Not exported: the CLI's internals, documented by its --help.
// ignore_for_file: public_member_api_docs

import 'dart:async';
import 'dart:io';

import 'package:args/command_runner.dart';

import '../plan_analyzer.dart';
import '../query_doctor.dart';
import '../schema_map.dart';
import 'db_commands.dart';
import 'report_command.dart';

/// Exit codes, following `sysexits.h` where one fits.
abstract final class ExitCode {
  /// Done, and nothing to fail on.
  static const ok = 0;

  /// `--fail` was given and there are (new) issues.
  static const issues = 1;

  /// Bad arguments.
  static const usage = 64;

  /// An input file is not what it should be (bad JSON, bad SQL, bad link).
  static const data = 65;

  /// An input file or directory does not exist.
  static const noInput = 66;

  /// An output file cannot be written.
  static const cantCreate = 73;
}

/// Thrown by commands to stop with [exitCode] and [message] on stderr.
class CliError implements Exception {
  CliError(this.exitCode, this.message);

  final int exitCode;
  final String message;
}

/// Runs the `drift_query_doctor` command line and returns its exit code.
///
/// [out] gets the requested output (a report, a diagram); [err] gets
/// diagnostics, so `--format json` output can be piped as is. [environment]
/// (default: the process environment) is where `--key-env` looks.
Future<int> runCli(
  List<String> args, {
  StringSink? out,
  StringSink? err,
  Map<String, String>? environment,
}) async {
  final o = out ?? stdout;
  final e = err ?? stderr;
  final env = environment ?? Platform.environment;
  final runner =
      CommandRunner<int>(
          'drift_query_doctor',
          'Finds drift queries that scan whole tables or sort without an '
              'index, and maps the schema.\n\n'
              'Exit codes: 0 ok, 1 issues found with --fail, 64 bad usage, '
              '65 bad input data or --link, 66 input not found, 73 cannot '
              'write output.',
        )
        ..addCommand(ReportCommand(o, e))
        ..addCommand(SchemaCommand(o, e, env))
        ..addCommand(ExplainCommand(o, e, env));
  try {
    return await runner.run(args) ?? ExitCode.ok;
  } on UsageException catch (error) {
    e.writeln('${error.message}\n\n${error.usage}');
    return ExitCode.usage;
  } on CliError catch (error) {
    e.writeln(error.message);
    return error.exitCode;
  }
}

/// Options shared by commands that filter issues.
extension IssueFilterOptions on Command<int> {
  void addFilterOptions() {
    argParser
      ..addMultiOption(
        'checks',
        help: 'Issue kinds to report and fail on.',
        allowed: [for (final k in IssueKind.values) k.name],
        defaultsTo: [for (final k in IssueKind.values) k.name],
      )
      ..addMultiOption(
        'allow-tables',
        help: 'Tables that may be scanned, e.g. small lookup tables.',
        valueHelp: 'table',
      );
  }

  Set<IssueKind> get checks => {
    for (final name in argResults!.multiOption('checks'))
      IssueKind.values.byName(name),
  };

  Set<String> get allowTables =>
      argResults!.multiOption('allow-tables').toSet();

  /// [report] with only the issues the filter options allow. A sort counts
  /// on the table [QueryReport.tableOf] gives it.
  QueryReport filtered(QueryReport report) => report.withIssues([
    for (final i in report.issues)
      if (checks.contains(i.kind) && !allowTables.contains(report.tableOf(i)))
        i,
  ]);

  /// `--link child.col=parent.col`, repeatable.
  void addLinkOption() {
    argParser.addMultiOption(
      'link',
      help:
          'Draw a join that has no foreign key, e.g. '
          'steps.recipe_id=recipes.id.',
      valueHelp: 'child.col=parent.col',
      splitCommas: false,
    );
  }

  /// The `--link` options, checked against [schema] so every format fails
  /// the same way on a bad one: exit code 65.
  Map<String, String> linksFor(SchemaMap schema) {
    final links = <String, String>{};
    for (final link in argResults!.multiOption('link')) {
      final parts = link.split('=');
      if (parts.length != 2) {
        throw CliError(
          ExitCode.data,
          'Bad --link: $link (expected child.col=parent.col)',
        );
      }
      links[parts[0]] = parts[1];
    }
    try {
      schema.checkLinks(links);
    } on ArgumentError catch (e) {
      throw CliError(
        ExitCode.data,
        'Bad --link: ${e.invalidValue} (${e.message})',
      );
    }
    return links;
  }

  /// Writes [text] to `--out` if given, else to [out].
  void emit(String text, StringSink out, {String? outPath}) {
    if (outPath == null) {
      out.write(text);
    } else {
      writeFile(outPath, text);
    }
  }

  /// Writes [text] to [path], creating its directory, or fails with exit
  /// code 73.
  void writeFile(String path, String text) {
    try {
      File(path)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    } on FileSystemException catch (e) {
      throw CliError(
        ExitCode.cantCreate,
        'Could not write $path: ${e.osError?.message ?? e.message}',
      );
    }
  }

  /// A positional argument, or a usage error naming it.
  String positional(int index, String name) {
    final rest = argResults!.rest;
    if (rest.length <= index) throw UsageException('Missing <$name>.', usage);
    return rest[index];
  }

  /// Fails with a usage error if there are more positionals than [count].
  void expectPositionals(int count) {
    if (argResults!.rest.length > count) {
      throw UsageException(
        'Unexpected arguments: ${argResults!.rest.skip(count).join(' ')}',
        usage,
      );
    }
  }
}
