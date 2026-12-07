import 'package:drift_query_doctor_flutter/src/ui/format.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('splitCallSite: member and short file with line', () {
    expect(
      splitCallSite('RecipesDao.byTitle (package:cookbook/data/dao.dart 12:5)'),
      (member: 'RecipesDao.byTitle', file: 'dao.dart:12'),
    );
    expect(splitCallSite('main.<fn>.<fn> (test/recipes_test.dart 30:7)'), (
      member: 'main.<fn>.<fn>',
      file: 'recipes_test.dart:30',
    ));
    expect(splitCallSite('PantryStore._watch (lib/pantry.dart)'), (
      member: 'PantryStore._watch',
      file: 'pantry.dart',
    ));
    expect(splitCallSite(null), isNull);
    expect(splitCallSite('no parentheses here'), isNull);
  });
}
