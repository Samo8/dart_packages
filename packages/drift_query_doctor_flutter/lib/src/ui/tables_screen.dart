import 'dart:async';

import 'package:drift_query_doctor/drift_query_doctor.dart';
// material_ui replaces this from Flutter 3.47, but needs Dart 3.13; this
// package supports Flutter 3.35 and later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../inspector.dart';
import 'filter.dart';
import 'format.dart';
import 'statement_screen.dart';
import 'widgets.dart';

/// Opens the detail of [sql].
void openStatement(
  BuildContext context,
  QueryDoctorInspector inspector,
  String sql,
) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    settings: const RouteSettings(name: 'query_doctor/statement'),
    builder: (_) => StatementScreen(inspector: inspector, sql: sql),
  ),
);

/// Every table, with how many statements have issues on it. Reads the
/// schema when shown; the refresh button reads it again.
class TablesTab extends StatefulWidget {
  /// The tables of [inspector]'s database.
  const TablesTab({super.key, required this.inspector});

  /// Whose database to show.
  final QueryDoctorInspector inspector;

  @override
  State<TablesTab> createState() => _TablesTabState();
}

class _TablesTabState extends State<TablesTab> {
  late Future<SchemaMap> _schema = widget.inspector.readSchema();

  @override
  Widget build(BuildContext context) => FutureBuilder<SchemaMap>(
    future: _schema,
    builder: (context, snap) {
      if (snap.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      final schema = snap.data ?? const SchemaMap([]);
      final report = widget.inspector.report(schema: schema);
      final withIssues = report.byTable(report.newReports);
      final notChecked = report.tablesNotChecked.toSet();
      final onlyWritten = report.tablesOnlyWritten.toSet();
      final names = {
        for (final t in schema.tables) t.name,
        // Without a schema, the tables statements named.
        for (final e in widget.inspector.store.statements) ...tablesOf(e),
      }.toList();
      int issues(String t) => withIssues[t]?.length ?? 0;
      names.sort((a, b) {
        final c = issues(b).compareTo(issues(a));
        return c != 0 ? c : a.compareTo(b);
      });
      return Column(
        children: [
          if (snap.hasError)
            ListTile(
              leading: const Icon(Icons.error_outline),
              title: Text('Could not read the schema: ${snap.error}'),
            ),
          ListTile(
            dense: true,
            title: Text(
              schema.tables.isEmpty
                  ? 'No schema yet: tables seen in statements'
                  : '${schema.tables.length} tables',
            ),
            trailing: IconButton(
              tooltip: 'Read the schema again',
              icon: const Icon(Icons.refresh),
              onPressed: () =>
                  setState(() => _schema = widget.inspector.readSchema()),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              itemCount: names.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final name = names[i];
                final n = issues(name);
                return ListTile(
                  leading: Icon(
                    n > 0
                        ? Icons.warning_amber_rounded
                        : Icons.table_chart_outlined,
                    color: n > 0 ? Theme.of(context).colorScheme.error : null,
                  ),
                  title: Text(name),
                  subtitle: Wrap(
                    spacing: 6,
                    children: [
                      Text(
                        n == 0
                            ? 'No issues'
                            : '$n statement${n == 1 ? '' : 's'} with issues',
                      ),
                      if (onlyWritten.contains(name))
                        const Tag('only written')
                      else if (notChecked.contains(name))
                        const Tag('not checked'),
                    ],
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      settings: const RouteSettings(name: 'query_doctor/table'),
                      builder: (_) => TableScreen(
                        inspector: widget.inspector,
                        table: name,
                        schema: schema,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      );
    },
  );
}

/// One table: columns, indexes, foreign keys in and out, the statements
/// that use it, and indexes suggested for it.
class TableScreen extends StatefulWidget {
  /// The detail of [table] in [schema].
  const TableScreen({
    super.key,
    required this.inspector,
    required this.table,
    required this.schema,
  });

  /// Where statements are recorded.
  final QueryDoctorInspector inspector;

  /// The table's name.
  final String table;

  /// The schema it is in; may be empty.
  final SchemaMap schema;

  @override
  State<TableScreen> createState() => _TableScreenState();
}

class _TableScreenState extends State<TableScreen> {
  StreamSubscription<void>? _changes;

  @override
  void initState() {
    super.initState();
    _changes = widget.inspector.store.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.table;
    final table = widget.schema.tables.where((t) => t.name == name).firstOrNull;
    final fkColumns = {
      for (final f in table?.foreignKeys ?? const <SchemaForeignKey>[])
        f.from: f,
    };
    final incoming = [
      for (final t in widget.schema.tables)
        for (final f in t.foreignKeys)
          if (f.table == name) (t.name, f),
    ];
    final statements = [
      for (final e in widget.inspector.store.statements)
        if (tablesOf(e).contains(name)) e,
    ];
    final suggestions = [
      for (final s
          in widget.inspector.report(schema: widget.schema).suggestedIndexes)
        if (s.table == name) s,
    ];
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (table == null)
            const Section(
              title: 'Columns',
              child: Text('Not in the schema, or the schema was not read.'),
            )
          else ...[
            Section(
              title: 'Columns',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final c in table.columns)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Wrap(
                        spacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(c.name, style: monospace),
                          Text(
                            [
                              c.type,
                              if (c.notNull) 'NOT NULL',
                            ].where((s) => s.isNotEmpty).join(' '),
                          ),
                          if (c.primaryKey > 0) const Tag('PK'),
                          if (c.boolean) const Tag('boolean'),
                          if (fkColumns[c.name] case final f?)
                            Tag(
                              '→ ${f.table}${f.to == null ? '' : '.${f.to}'}',
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            Section(
              title: 'Indexes',
              child: table.indexes.isEmpty
                  ? const Text('None')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final i in table.indexes)
                          Text(
                            '${i.name} (${i.columns.join(', ')})'
                            '${i.unique ? ' unique' : ''}',
                            style: monospace,
                          ),
                      ],
                    ),
            ),
            if (incoming.isNotEmpty)
              Section(
                title: 'Referenced by',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (from, f) in incoming)
                      Text('$from.${f.from}', style: monospace),
                  ],
                ),
              ),
          ],
          Section(
            title: 'Statements',
            child: statements.isEmpty
                ? const Text('None recorded.')
                : Column(
                    children: [
                      for (final e in statements)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          leading: Icon(
                            e.hasIssues
                                ? Icons.warning_amber_rounded
                                : Icons.check_circle_outline,
                            color: e.hasIssues
                                ? Theme.of(context).colorScheme.error
                                : null,
                          ),
                          title: Text(
                            oneLine(e.sql),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: monospace,
                          ),
                          subtitle: Text(
                            [
                              for (final k in {
                                for (final i in e.report?.issues ?? const [])
                                  i.kind,
                              })
                                kindLabel(k),
                              if (e.isTest) 'test',
                              '${e.runs}×',
                            ].join(' · '),
                          ),
                          onTap: () =>
                              openStatement(context, widget.inspector, e.sql),
                        ),
                    ],
                  ),
          ),
          if (suggestions.isNotEmpty)
            Section(
              title: 'Suggested indexes',
              copy: suggestions.map((s) => s.sql).join('\n'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final s in suggestions)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: CodeBlock(
                        s.lowValue == null
                            ? s.sql
                            : '${s.sql} -- ${s.lowValue}',
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
