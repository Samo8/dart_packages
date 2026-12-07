import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift_query_doctor_flutter_example/main.dart';
import 'package:drift_query_doctor_flutter_example/recipe_db.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('a search shows up in the inspector as a full scan', (
    tester,
  ) async {
    final inspector = QueryDoctorInspector(
      store: InspectorStore(throttle: Duration.zero),
    );
    final db = RecipeDb(
      NativeDatabase.memory().withQueryDoctorInspector(
        QueryDoctorOptions(onIssue: (_) {}),
        inspector,
      ),
    );
    addTearDown(() => tester.runAsync(db.close));

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) =>
            QueryDoctorOverlay(inspector: inspector, child: child!),
        home: RecipesScreen(db: db),
      ),
    );
    await tester.runAsync(() => db.recipesTitled('Flatbread'));
    await tester.pump(const Duration(milliseconds: 1));

    expect(
      inspector.store['SELECT * FROM recipes WHERE title = ?']!.hasIssues,
      isTrue,
    );
    await tester.tap(find.byIcon(Icons.storage));
    await tester.pumpAndSettle();
    expect(find.text('SELECT * FROM recipes WHERE title = ?'), findsOneWidget);
  });
}
