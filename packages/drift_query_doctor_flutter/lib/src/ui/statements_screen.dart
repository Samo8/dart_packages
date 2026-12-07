import 'dart:async';

// material_ui replaces this from Flutter 3.47, but needs Dart 3.13; this
// package supports Flutter 3.35 and later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';

import '../inspector.dart';
import '../store.dart';
import 'filter.dart';
import 'format.dart';
import 'statement_screen.dart';

/// The inspector's home: statements as they run, and a log of runs.
class StatementsScreen extends StatefulWidget {
  /// The home screen for [inspector].
  const StatementsScreen({super.key, required this.inspector});

  /// Whose statements to show.
  final QueryDoctorInspector inspector;

  @override
  State<StatementsScreen> createState() => _StatementsScreenState();
}

class _StatementsScreenState extends State<StatementsScreen> {
  StreamSubscription<void>? _changes;
  var _filter = const StatementFilter();

  InspectorStore get _store => widget.inspector.store;

  @override
  void initState() {
    super.initState();
    _changes = _store.changes.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  void _open(String sql) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'query_doctor/statement'),
      builder: (_) => StatementScreen(inspector: widget.inspector, sql: sql),
    ),
  );

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Query doctor'),
        actions: [
          IconButton(
            tooltip: 'Clear',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _store.clear,
          ),
        ],
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Statements'),
            Tab(text: 'Runs'),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          _StatementsTab(
            entries: _store.statements,
            filter: _filter,
            onFilter: (f) => setState(() => _filter = f),
            onOpen: _open,
          ),
          _RunsTab(runs: _store.runs, onOpen: _open),
        ],
      ),
    ),
  );
}

class _StatementsTab extends StatelessWidget {
  const _StatementsTab({
    required this.entries,
    required this.filter,
    required this.onFilter,
    required this.onOpen,
  });

  final List<StatementEntry> entries;
  final StatementFilter filter;
  final ValueChanged<StatementFilter> onFilter;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final shown = filter.apply(entries);
    final tables = {for (final e in entries) ...tablesOf(e)}.toList()..sort();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TextField(
            key: const Key('query_doctor_search'),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Search SQL, tables, call sites',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (q) => onFilter(filter.copyWith(search: q)),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('Issues only'),
                selected: filter.issuesOnly,
                onSelected: (v) => onFilter(filter.copyWith(issuesOnly: v)),
              ),
              for (final kind in IssueKind.values)
                FilterChip(
                  label: Text(kindLabel(kind)),
                  selected: filter.kinds.contains(kind),
                  onSelected: (v) => onFilter(
                    filter.copyWith(
                      kinds: v
                          ? {...filter.kinds, kind}
                          : ({...filter.kinds}..remove(kind)),
                    ),
                  ),
                ),
              _Menu<SourceFilter>(
                key: const Key('query_doctor_source'),
                label: switch (filter.source) {
                  SourceFilter.all => 'App and test',
                  SourceFilter.app => 'App code',
                  SourceFilter.test => 'Test code',
                },
                active: filter.source != SourceFilter.all,
                items: const {
                  SourceFilter.all: 'App and test',
                  SourceFilter.app: 'App code',
                  SourceFilter.test: 'Test code',
                },
                onSelected: (s) => onFilter(filter.copyWith(source: s)),
              ),
              _Menu<String>(
                key: const Key('query_doctor_table'),
                label: filter.table ?? 'All tables',
                active: filter.table != null,
                items: {'': 'All tables', for (final t in tables) t: t},
                onSelected: (t) => onFilter(
                  t.isEmpty
                      ? filter.copyWith(clearTable: true)
                      : filter.copyWith(table: t),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: shown.isEmpty
              ? _Empty(
                  entries.isEmpty
                      ? 'No statements yet. Use the app and they appear here.'
                      : 'No statements match.',
                )
              : ListView.separated(
                  itemCount: shown.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (_, i) => _StatementTile(
                    entry: shown[i],
                    onTap: () => onOpen(shown[i].sql),
                  ),
                ),
        ),
      ],
    );
  }
}

class _Menu<T> extends StatelessWidget {
  const _Menu({
    super.key,
    required this.label,
    required this.active,
    required this.items,
    required this.onSelected,
  });

  final String label;
  final bool active;
  final Map<T, String> items;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => PopupMenuButton<T>(
    onSelected: onSelected,
    itemBuilder: (_) => [
      for (final MapEntry(:key, :value) in items.entries)
        PopupMenuItem(value: key, child: Text(value)),
    ],
    child: Chip(
      label: Text(label),
      avatar: const Icon(Icons.arrow_drop_down),
      backgroundColor: active
          ? Theme.of(context).colorScheme.secondaryContainer
          : null,
    ),
  );
}

class _StatementTile extends StatelessWidget {
  const _StatementTile({required this.entry, required this.onTap});

  final StatementEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = entry.report;
    final kinds = {for (final i in report?.issues ?? const []) i.kind};
    final tables = tablesOf(entry).toList()..sort();
    return ListTile(
      onTap: onTap,
      leading: Icon(
        entry.hasIssues
            ? Icons.warning_amber_rounded
            : Icons.check_circle_outline,
        color: entry.hasIssues ? theme.colorScheme.error : null,
      ),
      title: Text(
        oneLine(entry.sql),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
      ),
      subtitle: Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final k in kinds) _Tag(kindLabel(k), error: true),
          if (entry.isTest) const _Tag('test'),
          if (tables.isNotEmpty) Text(tables.join(', ')),
          Text(
            '${entry.runs}× · max ${formatMs(entry.maxTime)}'
            '${entry.errors > 0 ? ' · ${entry.errors} failed' : ''}',
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.error = false});

  final String text;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: error ? scheme.errorContainer : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 11,
            color: error ? scheme.onErrorContainer : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _RunsTab extends StatelessWidget {
  const _RunsTab({required this.runs, required this.onOpen});

  final List<QueryRun> runs;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    if (runs.isEmpty) return const _Empty('No runs yet.');
    final theme = Theme.of(context);
    return ListView.separated(
      itemCount: runs.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (_, i) {
        final run = runs[i];
        final time = run.startedAt.toLocal();
        String two(int n) => n.toString().padLeft(2, '0');
        return ListTile(
          dense: true,
          onTap: () => onOpen(run.sql),
          leading: Text(run.kind.name.toUpperCase()),
          title: Text(
            oneLine(run.sql),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          ),
          subtitle: Text(
            '${two(time.hour)}:${two(time.minute)}:${two(time.second)}'
            '${run.rows == null ? '' : ' · ${run.rows} rows'}'
            '${run.error == null ? '' : ' · ${run.error}'}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: run.error == null
                ? null
                : TextStyle(color: theme.colorScheme.error),
          ),
          trailing: Text(formatMs(run.duration)),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
