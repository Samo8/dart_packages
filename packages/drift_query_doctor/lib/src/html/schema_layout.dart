import 'dart:math' as math;

import '../schema_map.dart';

/// A rectangle in diagram units (about one CSS pixel at 100% zoom).
class LayoutBox {
  /// A box at ([x], [y]) of size [w] x [h].
  const LayoutBox(this.x, this.y, this.w, this.h);

  /// Left edge.
  final double x;

  /// Top edge.
  final double y;

  /// Width.
  final double w;

  /// Height.
  final double h;

  /// Right edge.
  double get right => x + w;

  /// Bottom edge.
  double get bottom => y + h;

  /// Whether this box and [other] share any area.
  bool overlaps(LayoutBox other) =>
      x < other.right &&
      other.x < right &&
      y < other.bottom &&
      other.y < bottom;

  /// The gap between the two boxes; 0 if they touch or overlap.
  double distanceTo(LayoutBox other) {
    final dx = math.max(0.0, math.max(other.x - right, x - other.right));
    final dy = math.max(0.0, math.max(other.y - bottom, y - other.bottom));
    return math.sqrt(dx * dx + dy * dy);
  }

  /// This box moved by ([dx], [dy]).
  LayoutBox shift(double dx, double dy) => LayoutBox(x + dx, y + dy, w, h);

  /// The smallest box around [boxes].
  static LayoutBox around(Iterable<LayoutBox> boxes) {
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = double.negativeInfinity, y1 = double.negativeInfinity;
    for (final b in boxes) {
      x0 = math.min(x0, b.x);
      y0 = math.min(y0, b.y);
      x1 = math.max(x1, b.right);
      y1 = math.max(y1, b.bottom);
    }
    return LayoutBox(x0, y0, x1 - x0, y1 - y0);
  }

  @override
  String toString() => 'LayoutBox($x, $y, $w x $h)';
}

/// A join from [fromTable].[fromColumn] to [toTable].[toColumn]: a declared
/// foreign key, or a link passed by the user.
class SchemaJoin {
  /// A join; [declared] is true for a foreign key.
  const SchemaJoin({
    required this.fromTable,
    required this.fromColumn,
    required this.toTable,
    required this.toColumn,
    required this.declared,
  });

  /// The child table.
  final String fromTable;

  /// The child column.
  final String fromColumn;

  /// The parent table.
  final String toTable;

  /// The parent column.
  final String toColumn;

  /// True for a foreign key, false for a convention link.
  final bool declared;
}

/// One column as a card row shows it.
class CardRow {
  /// A row for [name].
  const CardRow(this.name, this.type, this.badges, this.indexes);

  /// The column name.
  final String name;

  /// A short type, e.g. `int`, `text`.
  final String type;

  /// `PK`, `FK` and `IDX` markers.
  final List<String> badges;

  /// Names of indexes that start with this column.
  final List<String> indexes;
}

/// Where every table card goes, computed the same way every time for the
/// same schema, so diagrams diff cleanly and tests can measure them.
///
/// The largest group of joined tables is drawn first and compact: its
/// most-joined table in the middle, the tables that join it on up to three
/// sides. Tables without joins are packed in a tight grid right next to it.
class SchemaLayout {
  SchemaLayout._(
    this.cards,
    this.rows,
    this.joins,
    this.unjoined,
    this.mainGroup,
    this.unjoinedLabel,
  );

  /// Card metrics, shared with the HTML renderer.
  static const headerHeight = 28.0;

  /// Height of one column row.
  static const rowHeight = 20.0;

  /// Width of one character in the 12px monospace card font.
  static const charWidth = 7.3;

  /// Horizontal padding inside a card.
  static const padding = 10.0;

  /// Space between cards.
  static const gap = 44.0;

  /// The card of each table.
  final Map<String, LayoutBox> cards;

  /// The rows of each table's card.
  final Map<String, List<CardRow>> rows;

  /// Every foreign key and link, including self-joins.
  final List<SchemaJoin> joins;

  /// Tables with no join to another table.
  final List<String> unjoined;

  /// The box around the largest group of joined tables, if there is one.
  final LayoutBox? mainGroup;

  /// Where the "No joins" label goes, if there are unjoined tables.
  final ({double x, double y})? unjoinedLabel;

  /// The box around every card.
  LayoutBox get bounds => cards.isEmpty
      ? const LayoutBox(0, 0, 0, 0)
      : LayoutBox.around(cards.values);

  /// Lays out [schema], joining tables by their foreign keys and [links]
  /// (`{'child.column': 'parent.column'}`).
  factory SchemaLayout.of(
    SchemaMap schema, {
    Map<String, String> links = const {},
  }) {
    final tables = {for (final t in schema.tables) t.name: t};
    final joins = <SchemaJoin>[
      for (final t in schema.tables)
        for (final f in t.foreignKeys)
          if (tables.containsKey(f.table))
            SchemaJoin(
              fromTable: t.name,
              fromColumn: f.from,
              toTable: f.table,
              toColumn: f.to ?? _primaryKey(tables[f.table]!),
              declared: true,
            ),
      for (final MapEntry(key: from, value: to) in links.entries)
        if (_split(from) case (final ft, final fc))
          if (_split(to) case (final tt, final tc))
            if (tables.containsKey(ft) && tables.containsKey(tt))
              SchemaJoin(
                fromTable: ft,
                fromColumn: fc,
                toTable: tt,
                toColumn: tc,
                declared: false,
              ),
    ];

    final rows = {for (final t in schema.tables) t.name: _rows(t, joins)};
    final sizes = {
      for (final t in schema.tables) t.name: _cardSize(t.name, rows[t.name]!),
    };

    // Undirected neighbours, self-joins left out.
    final neighbours = {for (final name in tables.keys) name: <String>{}};
    for (final j in joins) {
      if (j.fromTable == j.toTable) continue;
      neighbours[j.fromTable]!.add(j.toTable);
      neighbours[j.toTable]!.add(j.fromTable);
    }

    // Connected groups, found in name order so the result is stable.
    final groups = <List<String>>[];
    final seen = <String>{};
    for (final start in tables.keys.toList()..sort()) {
      if (!seen.add(start)) continue;
      final group = [start];
      for (var i = 0; i < group.length; i++) {
        for (final n in neighbours[group[i]]!.toList()..sort()) {
          if (seen.add(n)) group.add(n);
        }
      }
      groups.add(group..sort());
    }
    final joined =
        [
          for (final g in groups)
            if (g.length > 1) g,
        ]..sort(
          (a, b) => b.length != a.length
              ? b.length.compareTo(a.length)
              : a.first.compareTo(b.first),
        );
    final unjoined = [
      for (final g in groups)
        if (g.length == 1) g.single,
    ]..sort();

    final cards = <String, LayoutBox>{};
    LayoutBox? main;
    ({double x, double y})? label;

    if (joined.isEmpty) {
      // Nothing joins: one grid, about as wide as it is tall.
      final cols = math.max(1, math.sqrt(unjoined.length).ceil());
      _grid(unjoined, sizes, cols, 0, 0, cards);
      if (unjoined.isNotEmpty) label = (x: 0, y: -10);
    } else {
      cards.addAll(_group(joined.first, neighbours, sizes));
      main = LayoutBox.around([for (final t in joined.first) cards[t]!]);

      // Tables without joins first, so they sit closest to the main group,
      // then the smaller groups as blocks.
      final blocks = <(List<String>, Map<String, LayoutBox>)>[
        for (final t in unjoined)
          ([t], {t: LayoutBox(0, 0, sizes[t]!.w, sizes[t]!.h)}),
        for (final g in joined.skip(1)) (g, _group(g, neighbours, sizes)),
      ];
      // Try a column then a row, a row then a column, and rows only. Keep
      // the one closest to a landscape screen that leaves every table
      // without joins within one card width of the main group.
      final widest = sizes.values.map((s) => s.w).fold(0.0, math.max);
      Map<String, LayoutBox>? best;
      var bestScore = double.infinity;
      for (final sides in const [
        ['right', 'below'],
        ['below', 'right'],
        ['below'],
      ]) {
        final trial = Map.of(cards);
        final l = _ring(main, blocks, trial, unjoined.isNotEmpty, sides);
        final b = LayoutBox.around(trial.values);
        final far = unjoined.any((t) => trial[t]!.distanceTo(main!) > widest);
        // Wider than 1.8:1 risks sideways scrolling on a laptop screen.
        final score =
            (math.log(b.w / b.h) - math.log(1.6)).abs() +
            (b.w / b.h > 1.8 ? 1 : 0) +
            (far ? 10 : 0);
        if (score < bestScore - 1e-9) {
          bestScore = score;
          best = trial;
          label = l;
        }
      }
      cards
        ..clear()
        ..addAll(best!);
    }

    return SchemaLayout._(cards, rows, joins, unjoined, main, label);
  }

  /// Places [blocks] in rings around [main], filling [sides] in order (a
  /// column on the right, a row below), so every block in the first ring
  /// touches the main group's edge. Returns where the "No joins" label goes.
  static ({double x, double y})? _ring(
    LayoutBox main,
    List<(List<String>, Map<String, LayoutBox>)> blocks,
    Map<String, LayoutBox> cards,
    bool hasUnjoined,
    List<String> sides,
  ) {
    ({double x, double y})? label;
    var around = main;
    var i = 0;
    while (i < blocks.length) {
      var ringRight = around.right;
      var ringBottom = around.bottom;
      for (final side in sides) {
        if (i >= blocks.length) break;
        if (side == 'right') {
          final x = around.right + gap;
          var y = around.y;
          var placed = 0;
          // Down to the row below, if that row came first.
          final limit = math.max(around.bottom, ringBottom);
          while (i < blocks.length) {
            final box = LayoutBox.around(blocks[i].$2.values);
            if (placed > 0 && y + box.h > limit) {
              break;
            }
            if (label == null && hasUnjoined) label = (x: x, y: y - 10);
            _put(blocks[i].$2, box, x, y, cards);
            ringRight = math.max(ringRight, x + box.w);
            ringBottom = math.max(ringBottom, y + box.h);
            y += box.h + gap;
            placed++;
            i++;
          }
        } else {
          final y = ringBottom + gap;
          var x = around.x;
          var placed = 0;
          // Out to the column on the right, if that column came first.
          final limit = math.max(around.right, ringRight);
          while (i < blocks.length) {
            final box = LayoutBox.around(blocks[i].$2.values);
            if (placed > 0 && x + box.w > limit) {
              break;
            }
            if (label == null && hasUnjoined) label = (x: x, y: y - 10);
            _put(blocks[i].$2, box, x, y, cards);
            ringRight = math.max(ringRight, x + box.w);
            x += box.w + gap;
            placed++;
            i++;
          }
          ringBottom = math.max(
            ringBottom,
            LayoutBox.around(cards.values).bottom,
          );
        }
      }
      around = LayoutBox.around(cards.values);
    }
    return label;
  }

  static void _put(
    Map<String, LayoutBox> block,
    LayoutBox box,
    double x,
    double y,
    Map<String, LayoutBox> cards,
  ) {
    for (final MapEntry(key: t, value: b) in block.entries) {
      cards[t] = b.shift(x - box.x, y - box.y);
    }
  }

  static void _grid(
    List<String> names,
    Map<String, ({double w, double h})> sizes,
    int cols,
    double x0,
    double y0,
    Map<String, LayoutBox> cards,
  ) {
    final colW = List.filled(cols, 0.0);
    for (var i = 0; i < names.length; i++) {
      colW[i % cols] = math.max(colW[i % cols], sizes[names[i]]!.w);
    }
    var y = y0;
    for (var r = 0; r * cols < names.length; r++) {
      var x = x0;
      var rowH = 0.0;
      for (var c = 0; c < cols && r * cols + c < names.length; c++) {
        final name = names[r * cols + c];
        final s = sizes[name]!;
        cards[name] = LayoutBox(x, y, s.w, s.h);
        x += colW[c] + gap;
        rowH = math.max(rowH, s.h);
      }
      y += rowH + gap;
    }
  }

  /// Lays out one joined group around its most-joined table.
  static Map<String, LayoutBox> _group(
    List<String> group,
    Map<String, Set<String>> neighbours,
    Map<String, ({double w, double h})> sizes,
  ) {
    final hub =
        (group.toList()..sort((a, b) {
              final d = neighbours[b]!.length.compareTo(neighbours[a]!.length);
              return d != 0 ? d : a.compareTo(b);
            }))
            .first;

    // Breadth-first tree from the hub.
    final parent = <String, String>{};
    final depth = {hub: 0};
    final order = [hub];
    for (var i = 0; i < order.length; i++) {
      for (final n in neighbours[order[i]]!.toList()..sort()) {
        if (depth.containsKey(n)) continue;
        depth[n] = depth[order[i]]! + 1;
        parent[n] = order[i];
        order.add(n);
      }
    }
    final children = <String, List<String>>{};
    for (final t in order.skip(1)) {
      (children[parent[t]!] ??= []).add(t);
    }
    int subtree(String t) =>
        1 + (children[t] ?? const []).fold(0, (s, c) => s + subtree(c));

    // Hub neighbours, biggest subtree first, onto the least loaded side.
    final ring1 = [...?children[hub]]
      ..sort((a, b) {
        final d = subtree(b).compareTo(subtree(a));
        return d != 0 ? d : a.compareTo(b);
      });
    final sides = ring1.length >= 3
        ? ['right', 'left', 'below']
        : ['right', 'left'];
    final load = {for (final s in sides) s: 0.0};
    final side = <String, String>{};
    for (final t in ring1) {
      final pick = sides.reduce((a, b) => load[b]! < load[a]! ? b : a);
      side[t] = pick;
      final s = sizes[t]!;
      // A row below costs width; a column costs height, about twice as
      // precious on a landscape screen.
      load[pick] =
          load[pick]! + (pick == 'below' ? (s.w + gap) / 2 : s.h + gap);
    }
    for (final t in order.skip(1)) {
      side[t] ??= side[parent[t]!]!;
    }

    final hubSize = sizes[hub]!;
    final cards = {hub: LayoutBox(0, 0, hubSize.w, hubSize.h)};
    final hubBox = cards[hub]!;
    final centerY = hubBox.h / 2;
    final maxDepth = depth.values.fold(0, math.max);

    // Left and right: one column per depth, stacked around the hub's middle,
    // children in the order of their parents.
    for (final s in ['right', 'left']) {
      var edge = s == 'right' ? hubBox.right : hubBox.x;
      for (var d = 1; d <= maxDepth; d++) {
        final col = [
          for (final t in order)
            if (depth[t] == d && side[t] == s) t,
        ];
        if (col.isEmpty) break;
        final colW = col.map((t) => sizes[t]!.w).reduce(math.max);
        final colH =
            col.map((t) => sizes[t]!.h).reduce((a, b) => a + b) +
            gap * (col.length - 1);
        var y = centerY - colH / 2;
        final x = s == 'right' ? edge + gap : edge - gap - colW;
        for (final t in col) {
          final sz = sizes[t]!;
          // Right column: left-aligned; left column: right-aligned, so
          // edges to the hub stay short.
          cards[t] = LayoutBox(
            s == 'right' ? x : x + colW - sz.w,
            y,
            sz.w,
            sz.h,
          );
          y += sz.h + gap;
        }
        edge = s == 'right' ? x + colW : x;
      }
    }

    // Below: one row per depth, centred under the hub, kept clear of the
    // side columns.
    var top = hubBox.bottom;
    for (var d = 1; d <= maxDepth; d++) {
      final row = [
        for (final t in order)
          if (depth[t] == d && side[t] == 'below') t,
      ];
      if (row.isEmpty) break;
      final rowW =
          row.map((t) => sizes[t]!.w).reduce((a, b) => a + b) +
          gap * (row.length - 1);
      final x0 = hubBox.w / 2 - rowW / 2;
      final span = LayoutBox(x0, top, rowW, 1);
      for (final b in cards.values) {
        if (b.x < span.right && span.x < b.right) top = math.max(top, b.bottom);
      }
      var x = x0;
      final y = top + gap;
      for (final t in row) {
        final sz = sizes[t]!;
        cards[t] = LayoutBox(x, y, sz.w, sz.h);
        x += sz.w + gap;
      }
      top = y + row.map((t) => sizes[t]!.h).reduce(math.max);
    }

    // Move the group so its top-left is at (0, 0).
    final box = LayoutBox.around(cards.values);
    return {
      for (final MapEntry(key: t, value: b) in cards.entries)
        t: b.shift(-box.x, -box.y),
    };
  }

  static String _primaryKey(SchemaTable t) {
    for (final c in t.columns) {
      if (c.primaryKey == 1) return c.name;
    }
    return t.columns.isEmpty ? 'rowid' : t.columns.first.name;
  }

  static (String, String)? _split(String ref) {
    final dot = ref.lastIndexOf('.');
    if (dot <= 0 || dot == ref.length - 1) return null;
    return (ref.substring(0, dot), ref.substring(dot + 1));
  }

  static List<CardRow> _rows(SchemaTable t, List<SchemaJoin> joins) {
    final fk = {
      for (final j in joins)
        if (j.fromTable == t.name) j.fromColumn,
    };
    return [
      for (final c in t.columns)
        CardRow(
          c.name,
          c.boolean ? 'bool' : shortType(c.type),
          [
            if (c.primaryKey > 0) 'PK',
            if (fk.contains(c.name)) 'FK',
            if (t.indexes.any(
              (i) =>
                  i.origin != 'pk' &&
                  i.columns.isNotEmpty &&
                  i.columns.first == c.name,
            ))
              'IDX',
          ],
          [
            for (final i in t.indexes)
              if (i.columns.isNotEmpty && i.columns.first == c.name) i.name,
          ],
        ),
    ];
  }

  /// `INTEGER` -> `int`, `VARCHAR(20)` -> `varchar`, empty -> `any`.
  static String shortType(String type) {
    final word = RegExp(r'^\s*(\w+)').firstMatch(type)?.group(1);
    if (word == null) return 'any';
    return switch (word.toUpperCase()) {
      'INTEGER' || 'INT' || 'BIGINT' => 'int',
      'BOOLEAN' || 'BOOL' => 'bool',
      'NUMERIC' || 'DECIMAL' => 'num',
      'DOUBLE' || 'FLOAT' => 'real',
      _ => word.toLowerCase(),
    };
  }

  static ({double w, double h}) _cardSize(String name, List<CardRow> rows) {
    // Header: name and column count; rows: name, type, badges.
    final header = (name.length + 6) * charWidth;
    var row = 0.0;
    for (final r in rows) {
      row = math.max(
        row,
        (r.name.length + r.type.length + 2) * charWidth + r.badges.length * 30,
      );
    }
    final w = (math.max(header, row) + padding * 2).clamp(150.0, 420.0);
    return (w: w.ceilToDouble(), h: headerHeight + rows.length * rowHeight + 6);
  }
}
