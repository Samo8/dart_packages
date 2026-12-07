import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:flutter/material.dart'; // ignore: deprecated_member_use
import 'package:flutter_test/flutter_test.dart';

import 'support/seed.dart';

class _Routes extends NavigatorObserver {
  final names = <String?>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      names.add(route.settings.name);
}

void main() {
  late QueryDoctorInspector inspector;

  void seed() {
    inspector =
        QueryDoctorInspector(store: InspectorStore(throttle: Duration.zero))
          ..store.addReport(
            report('SELECT * FROM recipes', issues: [scan('recipes')]),
          );
  }

  Widget menuButton({bool rootNavigator = true}) => Builder(
    builder: (context) => TextButton(
      onPressed: () => QueryDoctorInspector.show(
        context,
        rootNavigator: rootNavigator,
        inspector: inspector,
      ),
      child: const Text('Developer menu: queries'),
    ),
  );

  testWidgets('show pushes the inspector on the root navigator', (
    tester,
  ) async {
    seed();
    final root = _Routes();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [root],
        home: Scaffold(body: menuButton()),
      ),
    );
    await tester.tap(find.text('Developer menu: queries'));
    await tester.pumpAndSettle();
    expect(root.names.last, 'query_doctor');
    expect(find.text('Query doctor'), findsOneWidget);
    expect(find.text('SELECT * FROM recipes'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Developer menu: queries'), findsOneWidget);
  });

  testWidgets('show can use the nearest navigator', (tester) async {
    seed();
    final root = _Routes(), nested = _Routes();
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [root],
        home: Navigator(
          observers: [nested],
          onGenerateRoute: (_) => MaterialPageRoute<void>(
            builder: (_) => Scaffold(body: menuButton(rootNavigator: false)),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Developer menu: queries'));
    await tester.pumpAndSettle();
    expect(nested.names.last, 'query_doctor');
    expect(root.names, isNot(contains('query_doctor')));
  });

  testWidgets('QueryDoctorScreen can be pushed by the app, for the default '
      'inspector', (tester) async {
    QueryDoctorInspector.instance.store.addReport(
      report(
        'SELECT * FROM pantry',
        tables: ['pantry'],
        issues: [scan('pantry')],
      ),
    );
    addTearDown(QueryDoctorInspector.instance.store.clear);
    await tester.pumpWidget(const MaterialApp(home: QueryDoctorScreen()));
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('SELECT * FROM pantry'), findsOneWidget);
  });

  group('enableOutsideDebug', () {
    tearDown(QueryDoctorInspector.resetOutsideDebug);

    test('is off by default; debug builds are enabled anyway', () {
      expect(QueryDoctorInspector.isEnabled, isTrue); // tests run in debug
    });

    test('can be called more than once', () {
      QueryDoctorInspector.enableOutsideDebug();
      QueryDoctorInspector.enableOutsideDebug();
      expect(QueryDoctorInspector.isEnabled, isTrue);
    });
  });
}
