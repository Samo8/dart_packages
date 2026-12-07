import 'package:drift/drift.dart';

/// A small recipe database for tests, made with plain SQL so it needs no
/// generated code. `recipes.title` has no index; `steps.recipe_id` has one.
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
        'CREATE TABLE recipes (id INTEGER PRIMARY KEY, title TEXT NOT NULL, '
        'minutes INTEGER NOT NULL)',
      );
      await customStatement(
        'CREATE TABLE steps (id INTEGER PRIMARY KEY, '
        'recipe_id INTEGER NOT NULL REFERENCES recipes (id), '
        'body TEXT NOT NULL)',
      );
      await customStatement(
        'CREATE INDEX steps_recipe_id ON steps (recipe_id)',
      );
    },
  );

  Future<int> addRecipe(String title, int minutes) => customInsert(
    'INSERT INTO recipes (title, minutes) VALUES (?, ?)',
    variables: [Variable.withString(title), Variable.withInt(minutes)],
  );

  Future<List<QueryRow>> recipesNamed(String title) => customSelect(
    'SELECT * FROM recipes WHERE title = ?',
    variables: [Variable.withString(title)],
  ).get();

  Future<List<QueryRow>> stepsOf(int recipeId) => customSelect(
    'SELECT * FROM steps WHERE recipe_id = ?',
    variables: [Variable.withInt(recipeId)],
  ).get();
}
