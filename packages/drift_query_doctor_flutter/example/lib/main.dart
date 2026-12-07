import 'package:drift/native.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
// material_ui replaces this from Flutter 3.47; the example keeps
// material.dart so it runs on the same Flutter versions as the package.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'recipe_db.dart';

void main() {
  final db = RecipeDb(
    // 1. Instead of withQueryDoctor(): also feeds the in-app inspector.
    //    Does nothing in release and profile builds.
    NativeDatabase.memory().withQueryDoctorInspector(
      const QueryDoctorOptions(
        callSitePackage: 'drift_query_doctor_flutter_example',
      ),
    ),
  );
  runApp(RecipesApp(db: db));
}

class RecipesApp extends StatelessWidget {
  const RecipesApp({super.key, required this.db});

  final RecipeDb db;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Recipes',
    theme: ThemeData(colorSchemeSeed: Colors.teal),
    // 2. Puts the inspector's button over the app in debug builds.
    builder: QueryDoctorInspector.builder,
    home: RecipesScreen(db: db),
  );
}

class RecipesScreen extends StatefulWidget {
  const RecipesScreen({super.key, required this.db});

  final RecipeDb db;

  @override
  State<RecipesScreen> createState() => _RecipesScreenState();
}

class _RecipesScreenState extends State<RecipesScreen> {
  late Future<List<Recipe>> _recipes = widget.db.recipes();
  bool _byTime = false;

  void _load({String search = ''}) => setState(() {
    _recipes = search.isEmpty
        ? widget.db.recipes(byTime: _byTime)
        : widget.db.recipesTitled(search);
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Recipes'),
      actions: [
        IconButton(
          tooltip: _byTime ? 'Sort by default' : 'Sort by time',
          icon: Icon(_byTime ? Icons.sort : Icons.timer_outlined),
          onPressed: () {
            _byTime = !_byTime;
            _load();
          },
        ),
      ],
    ),
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Exact title, e.g. Flatbread',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (q) => _load(search: q.trim()),
          ),
        ),
        Expanded(
          child: FutureBuilder<List<Recipe>>(
            future: _recipes,
            builder: (context, snap) {
              final recipes = snap.data;
              if (recipes == null) {
                return const Center(child: CircularProgressIndicator());
              }
              if (recipes.isEmpty) {
                return const Center(child: Text('No recipes'));
              }
              return ListView(
                children: [
                  for (final r in recipes)
                    ListTile(
                      title: Text(r.title),
                      subtitle: Text('${r.minutes} min'),
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => StepsScreen(db: widget.db, recipe: r),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class StepsScreen extends StatelessWidget {
  const StepsScreen({super.key, required this.db, required this.recipe});

  final RecipeDb db;
  final Recipe recipe;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(recipe.title)),
    body: FutureBuilder<List<String>>(
      future: db.stepsOf(recipe.id),
      builder: (context, snap) => ListView(
        children: [
          for (final (i, step) in (snap.data ?? const <String>[]).indexed)
            ListTile(leading: Text('${i + 1}'), title: Text(step)),
        ],
      ),
    ),
  );
}
