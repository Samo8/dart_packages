import 'package:drift_query_doctor/drift_query_doctor.dart';

SchemaColumn _col(String name, String type, {int pk = 0}) =>
    SchemaColumn(name: name, type: type, notNull: pk > 0, primaryKey: pk);

SchemaTable _table(
  String name,
  List<SchemaColumn> columns, {
  List<SchemaForeignKey> fks = const [],
  List<SchemaIndex> indexes = const [],
}) => SchemaTable(
  name: name,
  columns: columns,
  indexes: indexes,
  foreignKeys: fks,
);

/// A hub table (`recipes`) with four tables joined to it (two by foreign
/// key, two by convention link), a self-join and six tables without joins.
final hubSchema = SchemaMap([
  _table(
    'recipes',
    [
      _col('id', 'INTEGER', pk: 1),
      _col('based_on_id', 'INTEGER'),
      _col('cuisine', 'TEXT'),
      _col('created_at', 'INTEGER'),
      _col('title', 'TEXT'),
    ],
    indexes: const [
      SchemaIndex(
        name: 'recipes_cuisine',
        columns: ['cuisine'],
        unique: false,
        origin: 'c',
      ),
    ],
  ),
  for (final child in ['steps', 'reviews'])
    _table(
      child,
      [
        _col('id', 'INTEGER', pk: 1),
        _col('recipe_id', 'INTEGER'),
        _col('body', 'TEXT'),
        _col('created_at', 'INTEGER'),
      ],
      fks: const [
        SchemaForeignKey(from: 'recipe_id', table: 'recipes', to: 'id'),
      ],
    ),
  for (final child in ['photos', 'comments'])
    _table(child, [
      _col('id', 'INTEGER', pk: 1),
      _col('recipe_id', 'INTEGER'),
      _col('path', 'TEXT'),
    ]),
  for (final lone in [
    'units',
    'pantry',
    'timers',
    'shopping_list',
    'cookbooks',
    'preferences',
  ])
    _table(lone, [_col('id', 'INTEGER', pk: 1), _col('value', 'TEXT')]),
]);

/// Convention joins for [hubSchema], including the self-join.
const hubLinks = {
  'photos.recipe_id': 'recipes.id',
  'comments.recipe_id': 'recipes.id',
  'recipes.based_on_id': 'recipes.id',
};
