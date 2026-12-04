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
import 'encryption.dart';

Future<SchemaMap> _readSchema(Database db) =>
    SchemaMap.readWith((sql, args) async => [...db.select(sql, args)]);

const _json = JsonEncoder.withIndent('  ');

/// `schema <db-file>`: draws a `.sqlite` file, no app build needed.
class SchemaCommand extends Command<int> {
  SchemaCommand(this._out, this._err, this._env) {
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
    addKeyOptions();
  }

  final StringSink _out;
  // ignore: unused_field
  final StringSink _err;
  final Map<String, String> _env;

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
    final db = openDatabase(path, unlock(_env));
    try {
      final schema = await _readSchema(db);
      final links = linksFor(schema);
      final String text;
      {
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
  ExplainCommand(this._out, this._err, this._env) {
    argParser
      ..addOption(
        'format',
        abbr: 'f',
        allowed: ['text', 'json'],
        defaultsTo: 'text',
      )
      ..addMultiOption(
        'with-index',
        help:
            'A CREATE INDEX (or any statement) to apply to an in-memory copy '
            'of the file first; repeatable. Shows the plan before and after. '
            'The file itself is never changed: the statements run on an '
            'in-memory copy of its schema and statistics (no rows), read '
            'after an encrypted file is unlocked.',
        valueHelp: 'sql',
        splitCommas: false,
      )
      ..addFlag(
        'fail',
        negatable: false,
        help:
            'Exit with code 1 if the statement has issues (with --with-index: '
            'if it still has issues after).',
      );
    addFilterOptions();
    addKeyOptions();
  }

  final StringSink _out;
  final StringSink _err;
  final Map<String, String> _env;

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
    final withIndex = argResults!.multiOption('with-index');
    final json = argResults!.option('format') == 'json';

    final key = unlock(_env);
    final db = openDatabase(path, key);
    Database? copy;
    try {
      final before = await _explain(db, sql);
      if (withIndex.isEmpty) {
        if (json) {
          _out.writeln(
            _json.convert({
              'version': 1,
              ...before.report.toJson()..remove('callSite'),
              'suggestedIndexes': [
                for (final s in before.suggestions) s.toJson(),
              ],
            }),
          );
        } else {
          final r = before.report;
          _out
            ..writeln(r.issues.isEmpty ? 'OK: no issues.' : r.toString())
            ..writeln(r.issues.isEmpty ? 'Plan:\n${_indent(r.planText)}' : '');
          for (final s in before.suggestions) {
            _out.writeln(s);
          }
        }
        return _failIf(before.report.issues.isNotEmpty);
      }

      // The schema and statistics, read through the unlocked connection:
      // the file is never written, and no rows are copied.
      copy = planCopy(db);
      for (final statement in withIndex) {
        try {
          copy.execute(statement);
        } on SqliteException catch (e) {
          throw CliError(
            ExitCode.data,
            'sqlite: ${e.message} in --with-index "$statement"',
          );
        }
      }
      final after = await _explain(copy, sql);
      if (json) {
        Map<String, Object?> side(_Explained e) => {
          'plan': e.report.toJson()['plan'],
          'issues': e.report.toJson()['issues'],
          'suggestedIndexes': [for (final s in e.suggestions) s.toJson()],
        };
        _out.writeln(
          _json.convert({
            'version': 1,
            'sql': sql,
            'withIndex': withIndex,
            'before': side(before),
            'after': side(after),
          }),
        );
      } else {
        _out.write(_sideBySide(before.report, after.report, withIndex.length));
        for (final s in after.suggestions) {
          _out.writeln('Still suggested: $s');
        }
      }
      return _failIf(after.report.issues.isNotEmpty);
    } finally {
      copy?.close();
      db.close();
    }
  }

  int _failIf(bool issues) {
    if (argResults!.flag('fail') && issues) {
      _err.writeln('Failing: the statement has issues.');
      return ExitCode.issues;
    }
    return ExitCode.ok;
  }

  Future<_Explained> _explain(Database db, String sql) async {
    final List<PlanRow> plan;
    try {
      // checkNoTail: a second statement would be ignored without a word.
      final stmt = db.prepare('EXPLAIN QUERY PLAN $sql', checkNoTail: true);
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
    } on ArgumentError {
      throw CliError(ExitCode.data, 'explain takes one statement: $sql');
    }

    final tables = {for (final t in (await _readSchema(db)).tables) t.name};
    final analyzer = PlanAnalyzer(knownTables: tables);
    final report = filtered(
      QueryReport(
        sql: sql,
        plan: plan,
        issues: analyzer.analyze(plan, sql: sql),
        tables: analyzer.tablesRead(plan, sql: sql).toList()..sort(),
      ),
    );
    final issues = report.issues;
    return (
      report: report,
      suggestions: issues.isEmpty
          ? const <IndexSuggestion>[]
          : [
              for (final s in IndexSuggestion.forReport(report))
                if (!allowTables.contains(s.table)) s,
            ],
    );
  }

  /// Two columns: the plan and issues before, and after the `--with-index`
  /// statements.
  static String _sideBySide(QueryReport before, QueryReport after, int n) {
    List<String> column(String title, QueryReport r) => [
      title,
      '-' * title.length,
      ...r.planText.split('\n'),
      '',
      if (r.issues.isEmpty)
        'OK: no issues'
      else
        for (final i in r.issues)
          'Issue: ${i.kind.name}${i.table == null ? '' : ' on ${i.table}'}',
    ];
    final left = column('Before', before);
    final right = column(
      'After (with $n new statement${n == 1 ? '' : 's'})',
      after,
    );
    final width = left.fold(0, (w, l) => l.length > w ? l.length : w) + 4;
    final out = StringBuffer();
    for (var i = 0; i < left.length || i < right.length; i++) {
      final l = i < left.length ? left[i] : '';
      final r = i < right.length ? right[i] : '';
      out.writeln('${l.padRight(width)}$r'.trimRight());
    }
    return out.toString();
  }

  static String _indent(String text) =>
      text.split('\n').map((l) => '  $l').join('\n');
}

typedef _Explained = ({QueryReport report, List<IndexSuggestion> suggestions});
