import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';

import 'support/seed.dart';

void main() {
  late QueryDoctorInspector inspector;

  setUp(() {
    inspector = QueryDoctorInspector(
      store: InspectorStore(throttle: Duration.zero),
    );
  });

  Widget app({bool enabled = true}) => MaterialApp(
    builder: (context, child) => QueryDoctorOverlay(
      inspector: inspector,
      enabled: enabled,
      child: child!,
    ),
    home: const Scaffold(body: Text('Recipes')),
  );

  testWidgets('the badge counts app statements with issues', (tester) async {
    await tester.pumpWidget(app());
    expect(find.byKey(const Key('query_doctor_badge')), findsNothing);

    inspector.store
      ..addReport(report('SELECT * FROM recipes', issues: [scan('recipes')]))
      ..addReport(
        report(
          'SELECT * FROM steps',
          issues: [scan('steps')],
          callSite: testSite,
        ),
      );
    await tester.pump(const Duration(milliseconds: 1));
    expect(
      find.descendant(
        of: find.byKey(const Key('query_doctor_badge')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('tap opens the inspector, back closes it', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byIcon(Icons.storage));
    await tester.pumpAndSettle();
    expect(find.text('Query doctor'), findsOneWidget);
    expect(find.byIcon(Icons.storage), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Query doctor'), findsNothing);
    expect(find.text('Recipes'), findsOneWidget);
    expect(find.byIcon(Icons.storage), findsOneWidget);
  });

  testWidgets('long press hides the button', (tester) async {
    await tester.pumpWidget(app());
    await tester.longPress(find.byIcon(Icons.storage));
    await tester.pump();
    expect(find.byIcon(Icons.storage), findsNothing);
    expect(find.text('Recipes'), findsOneWidget);
  });

  testWidgets('the button can be dragged', (tester) async {
    await tester.pumpWidget(app());
    final before = tester.getCenter(find.byIcon(Icons.storage));
    await tester.drag(find.byIcon(Icons.storage), const Offset(-100, -200));
    await tester.pump();
    final after = tester.getCenter(find.byIcon(Icons.storage));
    expect(after.dx, lessThan(before.dx));
    expect(after.dy, lessThan(before.dy));
  });

  testWidgets('disabled, it builds only the app', (tester) async {
    await tester.pumpWidget(app(enabled: false));
    expect(find.text('Recipes'), findsOneWidget);
    expect(find.byIcon(Icons.storage), findsNothing);
  });

  testWidgets('QueryDoctorInspector.builder adds the button in debug', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        builder: QueryDoctorInspector.builder,
        home: Text('Recipes'),
      ),
    );
    expect(find.byIcon(Icons.storage), findsOneWidget);
  });
}
