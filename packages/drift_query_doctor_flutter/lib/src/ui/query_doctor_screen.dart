import 'dart:async';

// material_ui replaces this from Flutter 3.47, but needs Dart 3.13; this
// package supports Flutter 3.35 and later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';

import '../export.dart';
import '../inspector.dart';
import '../store.dart';
import 'filter.dart';
import 'format.dart';
import 'tables_screen.dart';
import 'widgets.dart';

/// The route that opens [QueryDoctorScreen], named `query_doctor`.
Route<void> queryDoctorRoute([QueryDoctorInspector? inspector]) =>
    MaterialPageRoute<void>(
      settings: const RouteSettings(name: 'query_doctor'),
      builder: (_) => QueryDoctorScreen(inspector: inspector),
    );

/// The inspector's home: statements as they run, a log of runs, and the
/// tables. Push it from your own developer menu, or use
/// `QueryDoctorInspector.show`.
class QueryDoctorScreen extends StatefulWidget {
  /// The home screen for [inspector], or for
  /// [QueryDoctorInspector.instance].
  const QueryDoctorScreen({super.key, this.inspector});

  /// Whose statements to show; [QueryDoctorInspector.instance] when null.
  final QueryDoctorInspector? inspector;

  @override
  State<QueryDoctorScreen> createState() => _QueryDoctorScreenState();
}

class _QueryDoctorScreenState extends State<QueryDoctorScreen> {
  StreamSubscription<void>? _changes;
  var _filter = const StatementFilter();

  QueryDoctorInspector get _inspector =>
      widget.inspector ?? QueryDoctorInspector.instance;

  InspectorStore get _store => _inspector.store;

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

  final _exportKey = GlobalKey();

  Future<void> _export(ExportFormat format) async {
    final text = await exportReport(_inspector, format);
    if (!mounted) return;
    await shareOrCopy(
      context,
      _inspector,
      format.fileName,
      text,
      format.label,
      origin: rectOf(_exportKey.currentContext),
    );
  }

  void _open(String sql) => openStatement(context, _inspector, sql);

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 3,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Query doctor'),
        actions: [
          PopupMenuButton<ExportFormat>(
            key: _exportKey,
            tooltip: 'Export',
            icon: const Icon(Icons.ios_share),
            onSelected: _export,
            itemBuilder: (_) => [
              for (final f in ExportFormat.values)
                PopupMenuItem(value: f, child: Text(f.label)),
            ],
          ),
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
            Tab(text: 'Tables'),
          ],
        ),
      ),
      body: TabBarView(
        children: [
          _StatementsTab(
            entries: _store.statements,
            isAccepted: _store.isAccepted,
            filter: _filter,
            onFilter: (f) => setState(() => _filter = f),
            onOpen: _open,
          ),
          _RunsTab(runs: _store.runs, onOpen: _open),
          TablesTab(inspector: _inspector),
        ],
      ),
    ),
  );
}

class _StatementsTab extends StatelessWidget {
  const _StatementsTab({
    required this.entries,
    required this.isAccepted,
    required this.filter,
    required this.onFilter,
    required this.onOpen,
  });

  final List<StatementEntry> entries;
  final bool Function(StatementEntry entry) isAccepted;
  final StatementFilter filter;
  final ValueChanged<StatementFilter> onFilter;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final shown = filter.apply(entries, isAccepted);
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
              _Menu<StatementSort>(
                key: const Key('query_doctor_sort'),
                label: 'Sort: ${_sortLabels[filter.sort]}',
                active: false,
                items: _sortLabels,
                onSelected: (s) => onFilter(filter.copyWith(sort: s)),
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
                    accepted: isAccepted(shown[i]),
                    onTap: () => onOpen(shown[i].sql),
                  ),
                ),
        ),
      ],
    );
  }
}

const _sortLabels = {
  StatementSort.impact: 'Impact',
  StatementSort.newest: 'Newest',
  StatementSort.mostRuns: 'Most runs',
};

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
  const _StatementTile({
    required this.entry,
    required this.accepted,
    required this.onTap,
  });

  final StatementEntry entry;
  final bool accepted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = entry.report;
    final kinds = <IssueKind>{
      for (final i in report?.issues ?? const <QueryIssue>[]) i.kind,
    };
    final tables = tablesOf(entry).toList()..sort();
    final site = splitCallSite(report?.callSite);
    final open = entry.hasIssues && !accepted;
    final sql = Text(
      oneLine(entry.sql),
      maxLines: site == null ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      style: monospace,
    );
    return ListTile(
      onTap: onTap,
      leading: Icon(
        open ? Icons.warning_amber_rounded : Icons.check_circle_outline,
        color: open ? theme.colorScheme.error : null,
      ),
      // The code that ran it leads; the SQL follows. A stream query
      // without one says so.
      title: switch (site) {
        final site? => Text(
          site.member,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        null when entry.isStream => const Text(QueryReport.streamLabel),
        null => sql,
      },
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (site != null) ...[Text(site.file), sql],
          if (site == null && entry.isStream) sql,
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final k in kinds) Tag(kindLabel(k), error: !accepted),
              if (accepted) const Tag('accepted'),
              if (entry.isStream) const Tag('stream'),
              if (entry.isTest) const Tag('test'),
              if (tables.isNotEmpty) Text(tables.join(', ')),
              if (entry.runs > 0)
                Text(
                  '${entry.runs}×'
                  '${entry.reruns > 0 ? ' (${entry.reruns} re-run${entry.reruns == 1 ? '' : 's'})' : ''}'
                  ' · ${typicalLabel(entry)}'
                  '${entry.errors > 0 ? ' · ${entry.errors} failed' : ''}',
                ),
            ],
          ),
        ],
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
          leading: Text(
            run.fromStream ? 'STREAM' : run.kind.name.toUpperCase(),
          ),
          title: Text(
            oneLine(run.sql),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: monospace,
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
