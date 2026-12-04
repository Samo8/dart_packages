// Not exported: the CLI's internals, documented by its --help.
// ignore_for_file: public_member_api_docs

import 'dart:convert';
import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:sqlite3/sqlite3.dart';

import '../index_suggestion.dart';
import '../plan_analyzer.dart';
import '../query_doctor.dart';
import '../schema_map.dart';
import 'cli.dart';

/// Opens [path] read-only, or fails with [ExitCode.noInput].
Database _open(String path) {
  if (!File(path).existsSync()) {
    throw CliError(ExitCode.noInput, 'No such database file: $path');
  }
  try {
    return sqlite3.open(path, mode: OpenMode.readOnly);
  } on SqliteException catch (e) {
    throw CliError(ExitCode.data, 'Cannot open $path: ${e.message}');
  }
}

Future<SchemaMap> _readSchema(Database db) =>
    SchemaMap.readWith((sql, args) async => [...db.select(sql, args)]);

const _json = JsonEncoder.withIndent('  ');

/// `schema <db-file>`: draws a `.sqlite` file, no app build needed.
class SchemaCommand extends Command<int> {
  SchemaCommand(this._out, this._err) {
    argParser
      ..addOption(
        'format',
        abbr: 'f',
        allowed: ['mermaid', 'markdown', 'json', 'html'],
        help:
            'Default: html if --out ends in .html, json if .json, md if .md, '
            'else mermaid.',
        allowedHelp: {
          'mermaid': 'An erDiagram, e.g. for a .mmd file.',
          'markdown':
              'The erDiagram in a Markdown page, drawn by GitHub and '
              'IDE previews.',
          'json': 'Tables, columns, indexes and foreign keys.',
          'html':
              'One self-contained page with an interactive diagram: zoom, '
              'pan, search, drag tables, save as SVG. No network needed.',
        },
      )
      ..addOption(
        'out',
        abbr: 'o',
        help: 'Write to this file instead of stdout.',
        valueHelp: 'file',
      );
    addLinkOption();
  }

  final StringSink _out;
  // ignore: unused_field
  final StringSink _err;

  @override
  String get name => 'schema';

  @override
  String get description =>
      'Draw the schema of a sqlite file, e.g. one copied from a device.';

  @override
  String get invocation =>
      '${runner!.executableName} $name <db-file> [options]';

  @override
  Future<int> run() async {
    final path = positional(0, 'db-file');
    expectPositionals(1);
    final db = _open(path);
    try {
      final schema = await _readSchema(db);
      final String text;
      try {
        final outPath = argResults!.option('out');
        final format =
            argResults!.option('format') ??
            switch (outPath) {
              final p? when p.endsWith('.html') || p.endsWith('.htm') => 'html',
              final p? when p.endsWith('.json') => 'json',
              final p? when p.endsWith('.md') => 'markdown',
              _ => 'mermaid',
            };
        text = switch (format) {
          'html' => schema.toHtml(
            links: links,
            title: 'Schema of ${File(path).uri.pathSegments.last}',
          ),
          'json' => '${_json.convert(schema.toJson())}\n',
          'markdown' =>
            '# Schema of ${File(path).uri.pathSegments.last}\n\n'
                '${schema.tables.length} '
                '${schema.tables.length == 1 ? 'table' : 'tables'}.\n\n'
                '```mermaid\n${schema.toMermaid(links: links)}```\n',
          _ => schema.toMermaid(links: links),
        };
      } on ArgumentError catch (e) {
        throw CliError(
          ExitCode.data,
          'Bad --link: ${e.invalidValue} (${e.message})',
        );
      }
      emit(text, _out, outPath: argResults!.option('out'));
      return ExitCode.ok;
    } finally {
      db.close();
    }
  }
}

/// `explain <db-file> <sql>`: checks one statement against a database file,
/// e.g. to try an index before changing the app.
class ExplainCommand extends Command<int> {
  ExplainCommand(this._out, this._err) {
    argParser
      ..addOption(
        'format',
        abbr: 'f',
        allowed: ['text', 'json'],
        defaultsTo: 'text',
      )
      ..addFlag(
        'fail',
        negatable: false,
        help: 'Exit with code 1 if the statement has issues.',
      );
    addFilterOptions();
  }

  final StringSink _out;
  final StringSink _err;

  @override
  String get name => 'explain';

  @override
  String get description =>
      'Check one SQL statement against a sqlite file. Parameters (?) are '
      'bound to NULL. Pass - as <sql> to read it from stdin.';

  @override
  String get invocation =>
      '${runner!.executableName} $name <db-file> <sql> [options]';

  @override
  Future<int> run() async {
    final path = positional(0, 'db-file');
    var sql = positional(1, 'sql');
    expectPositionals(2);
    if (sql == '-') sql = await stdin.transform(utf8.decoder).join();
    sql = sql.trim();

    final db = _open(path);
    try {
      final List<PlanRow> plan;
      try {
        final stmt = db.prepare('EXPLAIN QUERY PLAN $sql');
        try {
          plan = [
            for (final row in stmt.select(
              List<Object?>.filled(stmt.parameterCount, null),
            ))
              PlanRow.fromMap(row),
          ];
        } finally {
          stmt.close();
        }
      } on SqliteException catch (e) {
        throw CliError(ExitCode.data, 'sqlite: ${e.message}');
      }

      final tables = {for (final t in (await _readSchema(db)).tables) t.name};
      final issues = PlanAnalyzer(
        knownTables: tables,
      ).analyze(plan, sql: sql).where(keeps).toList();
      final report = QueryReport(sql: sql, plan: plan, issues: issues);
      final suggestions = issues.isEmpty
          ? const <IndexSuggestion>[]
          : IndexSuggestion.forReport(report);

      if (argResults!.option('format') == 'json') {
        _out.writeln(
          _json.convert({
            'version': 1,
            ...report.toJson()..remove('callSite'),
            'suggestedIndexes': [for (final s in suggestions) s.toJson()],
          }),
        );
      } else {
        _out
          ..writeln(issues.isEmpty ? 'OK: no issues.' : report.toString())
          ..writeln(issues.isEmpty ? 'Plan:\n${_indent(report.planText)}' : '');
        for (final s in suggestions) {
          _out.writeln(s);
        }
      }

      if (argResults!.flag('fail') && issues.isNotEmpty) {
        _err.writeln('Failing: the statement has issues.');
        return ExitCode.issues;
      }
      return ExitCode.ok;
    } finally {
      db.close();
    }
  }

  static String _indent(String text) =>
      text.split('\n').map((l) => '  $l').join('\n');
}
