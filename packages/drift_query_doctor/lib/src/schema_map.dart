import 'package:drift/drift.dart';

import 'html/html_diagram.dart';

/// A column read from `PRAGMA table_info`.
class SchemaColumn {
  /// A column as `PRAGMA table_info` describes it.
  const SchemaColumn({
    required this.name,
    required this.type,
    required this.notNull,
    required this.primaryKey,
    this.boolean = false,
  });

  /// Reads a column back from [toJson].
  factory SchemaColumn.fromJson(Map<String, Object?> json) => SchemaColumn(
    name: json['name']! as String,
    type: json['type']! as String,
    notNull: json['notNull']! as bool,
    primaryKey: json['primaryKey']! as int,
    boolean: json['boolean'] as bool? ?? false,
  );

  /// The column name.
  final String name;

  /// The declared type, e.g. `INTEGER` or `TEXT`; empty if none was given.
  final String type;

  /// Whether the column is `NOT NULL`.
  final bool notNull;

  /// Position in the primary key, starting at 1; 0 if not part of it.
  final int primaryKey;

  /// Whether the column holds a true/false flag: declared `BOOLEAN`, or
  /// limited to 0 and 1 by `CHECK ("col" IN (0, 1))`, as drift declares
  /// every `BoolColumn`. Drift binds the value as `?`, so the SQL alone
  /// cannot tell.
  final bool boolean;

  /// The column as JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'type': type,
    'notNull': notNull,
    'primaryKey': primaryKey,
    'boolean': boolean,
  };

  /// Whether [column] is a flag in a table created by [createSql].
  static bool isBoolean(String column, String type, String? createSql) {
    if (type.toUpperCase().startsWith('BOOL')) return true;
    if (createSql == null) return false;
    final name = RegExp.escape(column);
    return RegExp(
      '(?:"$name"|`$name`|\\[$name\\]|\\b$name\\b)\\s+IN\\s*'
      '\\(\\s*0\\s*,\\s*1\\s*\\)',
      caseSensitive: false,
    ).hasMatch(createSql);
  }
}

/// An index read from `PRAGMA index_list` and `PRAGMA index_info`.
class SchemaIndex {
  /// An index as `PRAGMA index_list` describes it.
  const SchemaIndex({
    required this.name,
    required this.columns,
    required this.unique,
    required this.origin,
  });

  /// Reads an index back from [toJson].
  factory SchemaIndex.fromJson(Map<String, Object?> json) => SchemaIndex(
    name: json['name']! as String,
    columns: (json['columns']! as List).cast<String>(),
    unique: json['unique']! as bool,
    origin: json['origin']! as String,
  );

  /// The index name; sqlite names automatic ones `sqlite_autoindex_*`.
  final String name;

  /// Indexed columns, in index order. Expression columns are left out.
  final List<String> columns;

  /// Whether the index is unique.
  final bool unique;

  /// `c` for `CREATE INDEX`, `u` for a `UNIQUE` constraint, `pk` for a
  /// primary key.
  final String origin;

  /// The index as JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'columns': columns,
    'unique': unique,
    'origin': origin,
  };
}

/// A foreign key read from `PRAGMA foreign_key_list`.
class SchemaForeignKey {
  /// A foreign key from [from] to [table].[to].
  const SchemaForeignKey({
    required this.from,
    required this.table,
    required this.to,
  });

  /// Reads a foreign key back from [toJson].
  factory SchemaForeignKey.fromJson(Map<String, Object?> json) =>
      SchemaForeignKey(
        from: json['from']! as String,
        table: json['table']! as String,
        to: json['to'] as String?,
      );

  /// Column in the referencing table.
  final String from;

  /// Referenced table.
  final String table;

  /// Referenced column; null when it is the referenced table's primary key.
  final String? to;

  /// The foreign key as JSON.
  Map<String, Object?> toJson() => {'from': from, 'table': table, 'to': to};
}

/// A table with its columns, indexes and foreign keys.
class SchemaTable {
  /// A table named [name].
  const SchemaTable({
    required this.name,
    required this.columns,
    required this.indexes,
    required this.foreignKeys,
  });

  /// Reads a table back from [toJson].
  factory SchemaTable.fromJson(Map<String, Object?> json) => SchemaTable(
    name: json['name']! as String,
    columns: [
      for (final c in (json['columns']! as List).cast<Map<String, Object?>>())
        SchemaColumn.fromJson(c),
    ],
    indexes: [
      for (final i in (json['indexes']! as List).cast<Map<String, Object?>>())
        SchemaIndex.fromJson(i),
    ],
    foreignKeys: [
      for (final f
          in (json['foreignKeys']! as List).cast<Map<String, Object?>>())
        SchemaForeignKey.fromJson(f),
    ],
  );

  /// The table name.
  final String name;

  /// Columns in declaration order.
  final List<SchemaColumn> columns;

  /// Indexes sorted by name, including ones for keys and `UNIQUE`.
  final List<SchemaIndex> indexes;

  /// Declared foreign keys.
  final List<SchemaForeignKey> foreignKeys;

  /// The table as JSON.
  Map<String, Object?> toJson() => {
    'name': name,
    'columns': [for (final c in columns) c.toJson()],
    'indexes': [for (final i in indexes) i.toJson()],
    'foreignKeys': [for (final f in foreignKeys) f.toJson()],
  };
}

/// Tables, columns, indexes and foreign keys of a live sqlite database.
///
/// Read at runtime, so it also covers tables made with `customStatement`
/// that drift's generated code does not know about.
class SchemaMap {
  /// A schema of [tables].
  const SchemaMap(this.tables);

  /// Reads a schema back from [toJson].
  factory SchemaMap.fromJson(Map<String, Object?> json) => SchemaMap([
    for (final t in (json['tables']! as List).cast<Map<String, Object?>>())
      SchemaTable.fromJson(t),
  ]);

  /// Tables sorted by name. sqlite's own `sqlite_*` tables are left out.
  final List<SchemaTable> tables;

  /// Reads the schema of [db].
  static Future<SchemaMap> read(DatabaseConnectionUser db) => readWith(
    (sql, args) async => [
      for (final r
          in await db
              .customSelect(
                sql,
                variables: [for (final a in args) Variable.withString(a)],
              )
              .get())
        r.data,
    ],
  );

  /// Reads the schema through [select], which runs one `SELECT` with string
  /// arguments and returns its rows. Use it for a database opened without
  /// drift, such as a `.sqlite` file opened with `package:sqlite3`.
  static Future<SchemaMap> readWith(
    Future<List<Map<String, Object?>>> Function(String sql, List<String> args)
    select,
  ) async {
    // Sorted in Dart, not with ORDER BY: a sort in SQL would show up as a
    // temp B-tree when the doctor is attached to the same database.
    Future<List<Map<String, Object?>>> rows(
      String sql,
      String? arg,
      List<String> orderBy,
    ) async {
      final result = await select(sql, [?arg]);
      int compare(Map<String, Object?> a, Map<String, Object?> b) {
        for (final key in orderBy) {
          final c = (a[key]! as Comparable<Object>).compareTo(b[key]!);
          if (c != 0) return c;
        }
        return 0;
      }

      return [...result]..sort(compare);
    }

    final create = {
      for (final r in await rows(
        "SELECT name, sql FROM sqlite_schema WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite\\_%' ESCAPE '\\'",
        null,
        ['name'],
      ))
        r['name']! as String: r['sql'] as String?,
    };

    return SchemaMap([
      for (final MapEntry(key: name, value: createSql) in create.entries)
        SchemaTable(
          name: name,
          columns: [
            for (final c in await rows(
              'SELECT * FROM pragma_table_info(?)',
              name,
              ['cid'],
            ))
              SchemaColumn(
                name: c['name']! as String,
                type: c['type']! as String,
                notNull: c['notnull'] == 1,
                primaryKey: c['pk']! as int,
                boolean: SchemaColumn.isBoolean(
                  c['name']! as String,
                  c['type']! as String,
                  createSql,
                ),
              ),
          ],
          indexes: [
            for (final i in await rows(
              'SELECT * FROM pragma_index_list(?)',
              name,
              ['name'],
            ))
              SchemaIndex(
                name: i['name']! as String,
                unique: i['unique'] == 1,
                origin: i['origin']! as String,
                columns: [
                  for (final c in await rows(
                    'SELECT name, seqno FROM pragma_index_info(?)',
                    i['name']! as String,
                    ['seqno'],
                  ))
                    if (c['name'] case final String col) col,
                ],
              ),
          ],
          foreignKeys: [
            for (final f in await rows(
              'SELECT * FROM pragma_foreign_key_list(?)',
              name,
              ['id', 'seq'],
            ))
              SchemaForeignKey(
                from: f['from']! as String,
                table: f['table']! as String,
                to: f['to'] as String?,
              ),
          ],
        ),
    ]);
  }

  /// A stable JSON shape for agents and tools.
  Map<String, Object?> toJson() => {
    'tables': [for (final t in tables) t.toJson()],
  };

  /// One self-contained HTML page with an interactive diagram: zoom, pan,
  /// search, drag tables and save as SVG. It opens from `file://` with no
  /// network. [links] are drawn as in [toMermaid].
  String toHtml({Map<String, String> links = const {}, String? title}) =>
      renderHtml(schema: this, links: links, title: title);

  /// A Mermaid `erDiagram` that GitHub and most IDEs draw as a diagram.
  ///
  /// Columns are marked `PK` / `FK`. Index names are left out, so GitHub
  /// draws narrow boxes; [toJson] and the HTML diagram list them.
  ///
  /// [links] connects tables that join by convention instead of a declared
  /// foreign key, as `{'child.column': 'parent.column'}`. They are drawn
  /// dashed, so they stay apart from real foreign keys. Without them such a
  /// schema is a set of unconnected boxes.
  String toMermaid({Map<String, String> links = const {}}) {
    final parsed = checkLinks(links);
    final out = StringBuffer('erDiagram\n');
    for (final t in tables) {
      final fkColumns = {for (final f in t.foreignKeys) f.from};
      out.writeln('  ${_id(t.name)} {');
      for (final c in t.columns) {
        final keys = [
          if (c.primaryKey > 0) 'PK',
          if (fkColumns.contains(c.name)) 'FK',
        ];
        out.write('    ${_id(c.type.isEmpty ? 'ANY' : c.type)} ${_id(c.name)}');
        if (keys.isNotEmpty) out.write(' ${keys.join(', ')}');
        out.writeln();
      }
      out.writeln('  }');
    }
    for (final t in tables) {
      for (final f in t.foreignKeys) {
        out.writeln(
          '  ${_id(t.name)} }o--|| ${_id(f.table)} : '
          '"${f.from} -> ${f.to ?? 'pk'}"',
        );
      }
    }
    for (final ((fromTable, fromColumn), (toTable, toColumn)) in parsed) {
      out.writeln(
        '  ${_id(fromTable)} }o..|| ${_id(toTable)} : '
        '"$fromColumn -> $toColumn"',
      );
    }
    return out.toString();
  }

  /// [links] split into `(table, column)` pairs. Throws an [ArgumentError]
  /// for one that is not `table.column` or names a table not in [tables].
  List<((String, String), (String, String))> checkLinks(
    Map<String, String> links,
  ) => [
    for (final MapEntry(key: from, value: to) in links.entries)
      (_column(from, 'from'), _column(to, 'to')),
  ];

  /// Splits `table.column` and checks the table exists.
  (String, String) _column(String ref, String side) {
    final dot = ref.lastIndexOf('.');
    if (dot <= 0 || dot == ref.length - 1) {
      throw ArgumentError.value(ref, 'links', 'Expected "table.column"');
    }
    final table = ref.substring(0, dot);
    if (!tables.any((t) => t.name == table)) {
      throw ArgumentError.value(ref, 'links', 'Unknown table "$table" ($side)');
    }
    return (table, ref.substring(dot + 1));
  }

  /// Mermaid identifiers allow letters, digits, `_` and `-`.
  static String _id(String name) =>
      name.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
}
