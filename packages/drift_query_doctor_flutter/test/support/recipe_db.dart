// QueryStreamFetcher is not exported by drift. It lets this plain-SQL test
// database (no generated tables) make a stream that re-runs when `recipes`
// changes.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member
import 'package:drift/drift.dart';
import 'package:drift/src/runtime/executor/stream_queries.dart'
    show QueryStreamFetcher;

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

  Future<List<QueryRow>> recipesNamed(String title) => _named(title).get();

  Selectable<QueryRow> _named(String title) => customSelect(
    'SELECT * FROM recipes WHERE title = ?',
    variables: [Variable.withString(title)],
  );

  /// Watches [recipesNamed]: drift's stream store runs it when listened to
  /// and again after [addRecipeAndNotify].
  Stream<List<QueryRow>> watchRecipesNamed(String title) => createStream(
    QueryStreamFetcher(
      readsFrom: const TableUpdateQuery.onTableName('recipes'),
      // A tear-off of drift's own get, so no frame of this file runs the
      // query, as with generated code.
      fetchData: _named(title).get,
    ),
  );

  /// [addRecipe], then tells streams that `recipes` changed. With plain
  /// SQL, drift cannot tell by itself.
  Future<void> addRecipeAndNotify(String title, int minutes) async {
    await addRecipe(title, minutes);
    notifyUpdates({const TableUpdate('recipes')});
  }

  Future<List<QueryRow>> stepsOf(int recipeId) => customSelect(
    'SELECT * FROM steps WHERE recipe_id = ?',
    variables: [Variable.withInt(recipeId)],
  ).get();
}
