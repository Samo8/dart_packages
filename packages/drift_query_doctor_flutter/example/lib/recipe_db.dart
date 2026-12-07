import 'package:drift/drift.dart';

/// A recipe database made with plain SQL, so the example needs no code
/// generation. `recipes.title` and `recipes.minutes` have no index;
/// `steps.recipe_id` has one.
class RecipeDb extends GeneratedDatabase {
  RecipeDb(super.executor);

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await customStatement(
        'CREATE TABLE recipes (id INTEGER PRIMARY KEY, '
        'title TEXT NOT NULL, minutes INTEGER NOT NULL, '
        'vegan INTEGER NOT NULL CHECK (vegan IN (0, 1)))',
      );
      await customStatement(
        'CREATE TABLE steps (id INTEGER PRIMARY KEY, '
        'recipe_id INTEGER NOT NULL REFERENCES recipes (id), '
        'position INTEGER NOT NULL, body TEXT NOT NULL)',
      );
      await customStatement(
        'CREATE INDEX steps_recipe_id ON steps (recipe_id)',
      );
      await batch((b) {
        for (final (title, minutes, vegan, steps) in _seed) {
          b.customStatement(
            'INSERT INTO recipes (title, minutes, vegan) VALUES (?, ?, ?)',
            [title, minutes, vegan ? 1 : 0],
          );
          for (final (i, body) in steps.indexed) {
            b.customStatement(
              'INSERT INTO steps (recipe_id, position, body) '
              'VALUES ((SELECT max(id) FROM recipes), ?, ?)',
              [i + 1, body],
            );
          }
        }
      });
    },
  );

  /// Every recipe, by title or by time.
  Future<List<Recipe>> recipes({bool byTime = false}) async => [
    for (final r in await customSelect(
      'SELECT * FROM recipes ORDER BY ${byTime ? 'minutes' : 'id'}',
    ).get())
      Recipe.fromRow(r),
  ];

  /// Recipes whose title is exactly [title]: a full scan, as `title` has
  /// no index.
  Future<List<Recipe>> recipesTitled(String title) async => [
    for (final r in await customSelect(
      'SELECT * FROM recipes WHERE title = ?',
      variables: [Variable.withString(title)],
    ).get())
      Recipe.fromRow(r),
  ];

  /// The steps of recipe [id], through the index on `steps.recipe_id`.
  Future<List<String>> stepsOf(int id) async => [
    for (final r in await customSelect(
      'SELECT body FROM steps WHERE recipe_id = ? ORDER BY position',
      variables: [Variable.withInt(id)],
    ).get())
      r.read<String>('body'),
  ];
}

class Recipe {
  const Recipe(this.id, this.title, this.minutes);

  factory Recipe.fromRow(QueryRow r) => Recipe(
    r.read<int>('id'),
    r.read<String>('title'),
    r.read<int>('minutes'),
  );

  final int id;
  final String title;
  final int minutes;
}

const _seed = [
  ('Lentil soup', 40, true, ['Rinse the lentils.', 'Simmer with stock.']),
  ('Flatbread', 25, true, ['Mix flour and water.', 'Cook in a hot pan.']),
  ('Pancakes', 20, false, ['Whisk the batter.', 'Fry until golden.']),
  ('Tomato salad', 10, true, ['Slice the tomatoes.', 'Dress with oil.']),
];
