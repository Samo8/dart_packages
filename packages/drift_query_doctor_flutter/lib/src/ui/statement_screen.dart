import 'dart:async';

import 'package:drift_query_doctor/drift_query_doctor.dart';
// material_ui replaces this from Flutter 3.47, but needs Dart 3.13; this
// package supports Flutter 3.35 and later.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../export.dart';
import '../inspector.dart';
import '../store.dart';
import 'format.dart';
import 'widgets.dart';

/// One statement: its SQL, plan, call site, issues, suggested indexes and
/// timings.
class StatementScreen extends StatefulWidget {
  /// The detail of [sql] in [inspector].
  const StatementScreen({
    super.key,
    required this.inspector,
    required this.sql,
  });

  /// Where the statement is recorded.
  final QueryDoctorInspector inspector;

  /// The statement.
  final String sql;

  @override
  State<StatementScreen> createState() => _StatementScreenState();
}

class _StatementScreenState extends State<StatementScreen> {
  StreamSubscription<void>? _changes;
  SchemaMap _schema = const SchemaMap([]);

  @override
  void initState() {
    super.initState();
    _changes = widget.inspector.store.changes.listen((_) {
      if (mounted) setState(() {});
    });
    // Suggestions are better with the schema: existing indexes and boolean
    // columns. Without it they still show.
    widget.inspector.readSchema().then((schema) {
      if (mounted) setState(() => _schema = schema);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _changes?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.inspector.store;
    final entry = store[widget.sql];
    final accepted = entry != null && store.isAccepted(entry);
    final report = entry?.report;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Statement'),
        actions: [
          if (entry != null && entry.hasIssues)
            accepted
                ? IconButton(
                    tooltip: 'Unaccept',
                    icon: const Icon(Icons.undo),
                    onPressed: () => store.unaccept(widget.sql),
                  )
                : IconButton(
                    tooltip: 'Accept',
                    icon: const Icon(Icons.done_all),
                    onPressed: () => store.accept(widget.sql),
                  ),
          if (entry != null)
            Builder(
              builder: (button) => IconButton(
                tooltip: 'Share as Markdown',
                icon: const Icon(Icons.ios_share),
                onPressed: () => shareOrCopy(
                  context,
                  widget.inspector,
                  'query_doctor_statement.md',
                  statementMarkdown(
                    entry,
                    report == null ? const [] : _suggestionsFor(report),
                  ),
                  'statement',
                  origin: rectOf(button),
                ),
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (report != null && report.issues.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Wrap(
                spacing: 6,
                children: [
                  for (final k in {for (final i in report.issues) i.kind})
                    Tag(kindLabel(k), error: !accepted),
                  if (accepted) const Tag('accepted'),
                  if (report.isTestCallSite) const Tag('test'),
                ],
              ),
            ),
          Section(title: 'SQL', copy: widget.sql, child: CodeBlock(widget.sql)),
          if (report == null)
            Section(
              title: 'Plan',
              child: Text(
                entry == null
                    ? 'This statement was cleared.'
                    : 'Not checked. The doctor explains SELECT, UPDATE and '
                          'DELETE statements, and records INSERTs with their '
                          'table.',
              ),
            )
          else ...[
            if (report.isChecked)
              Section(
                title: 'Plan',
                copy: report.planText,
                child: _PlanTree(report),
              ),
            if (report.callSite case final site?)
              Section(
                title: 'Call site',
                copy: site,
                child: SelectableText(
                  report.isStream ? '$site (stream)' : site,
                  style: monospace,
                ),
              )
            else if (entry?.isStream ?? false)
              const Section(
                title: 'Call site',
                child: Text(
                  '${QueryReport.streamLabel}. Add .traced() to the watch() '
                  'call to see the line that created it.',
                ),
              ),
            if (report.tables.isNotEmpty)
              Section(
                title: report.isWrite ? 'Tables written' : 'Tables read',
                child: Text(report.tables.join(', ')),
              ),
            if (report.issues.isNotEmpty)
              Section(
                title: 'Issues',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final i in report.issues) _IssueRow(report, i),
                  ],
                ),
              ),
            ..._suggestions(report),
          ],
          if (entry != null && entry.runs > 0)
            Section(title: 'Runs', child: _Timings(entry)),
        ],
      ),
    );
  }

  List<IndexSuggestion> _suggestionsFor(QueryReport report) =>
      report.issues.isEmpty
      ? const []
      : widget.inspector
            .report(schema: _schema, includeTests: true)
            .suggestionsFor(report);

  List<Widget> _suggestions(QueryReport report) {
    if (report.issues.isEmpty) return const [];
    final suggestions = _suggestionsFor(report);
    if (suggestions.isEmpty) return const [];
    return [
      Section(
        title: 'Suggested indexes',
        copy: suggestions.map((s) => s.sql).join('\n'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final s in suggestions) _SuggestionRow(s)],
        ),
      ),
    ];
  }
}

class _PlanTree extends StatelessWidget {
  const _PlanTree(this.report);

  final QueryReport report;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bad = {for (final i in report.issues) i.detail};
    final depth = <int, int>{0: -1};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final r in report.plan)
          Padding(
            padding: EdgeInsets.only(
              left: 16.0 * (depth[r.id] = (depth[r.parent] ?? -1) + 1),
              bottom: 2,
            ),
            child: Text(
              r.detail,
              style: monospace.copyWith(
                color: bad.contains(r.detail) ? scheme.error : null,
                fontWeight: bad.contains(r.detail) ? FontWeight.bold : null,
              ),
            ),
          ),
      ],
    );
  }
}

class _IssueRow extends StatelessWidget {
  const _IssueRow(this.report, this.issue);

  final QueryReport report;
  final QueryIssue issue;

  @override
  Widget build(BuildContext context) {
    final table = report.tableOf(issue);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${kindLabel(issue.kind)}${table == null ? '' : ' on $table'}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(kindHelp(issue.kind)),
        ],
      ),
    );
  }
}

class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow(this.suggestion);

  final IndexSuggestion suggestion;

  @override
  Widget build(BuildContext context) {
    final low = suggestion.lowValue;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CodeBlock(suggestion.sql),
                if (low != null)
                  Text('Low value: $low.')
                else if (suggestion.candidate)
                  const Text(
                    'Candidate from WHERE / ORDER BY: check how selective '
                    'the columns are first.',
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Copy ${suggestion.name}',
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () => copyText(context, suggestion.sql, 'index'),
          ),
        ],
      ),
    );
  }
}

class _Timings extends StatelessWidget {
  const _Timings(this.entry);

  final StatementEntry entry;

  @override
  Widget build(BuildContext context) {
    final first = entry.firstTime;
    final typical = entry.typicalTime;
    const check = 'includes plan check';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${entry.runs} run${entry.runs == 1 ? '' : 's'}'
          '${entry.errors > 0 ? ', ${entry.errors} failed' : ''}',
        ),
        if (entry.isStream)
          Text(
            'Re-runs after table changes: ${entry.reruns} '
            '(first fetch not counted)',
          ),
        if (typical != null)
          Text('Typical (median after the first): ${formatMs(typical)}'),
        if (first != null) Text('First run: ${formatMs(first)} ($check)'),
        Text(
          'Max: ${formatMs(entry.maxTime)}'
          '${entry.maxIsFirst ? ' (first run, $check)' : ''}',
        ),
        Text('Total: ${formatMs(entry.totalTime)}'),
      ],
    );
  }
}
