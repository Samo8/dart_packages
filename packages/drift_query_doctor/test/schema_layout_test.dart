import 'dart:math' as math;

import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:drift_query_doctor/src/html/schema_layout.dart';
import 'package:test/test.dart';

import 'support/schema_fixture.dart';

void main() {
  final layout = SchemaLayout.of(hubSchema, links: hubLinks);
  final cards = layout.cards;

  test('every table has a card and no two cards overlap', () {
    expect(cards.keys, unorderedEquals(hubSchema.tables.map((t) => t.name)));
    final names = cards.keys.toList();
    for (var i = 0; i < names.length; i++) {
      for (var j = i + 1; j < names.length; j++) {
        expect(
          cards[names[i]]!.overlaps(cards[names[j]]!),
          isFalse,
          reason:
              '${names[i]} ${cards[names[i]]} and '
              '${names[j]} ${cards[names[j]]}',
        );
      }
    }
  });

  test('the most-joined table is in the middle of its group', () {
    final hub = cards['recipes']!;
    final main = layout.mainGroup!;
    expect(layout.unjoined, [
      'cookbooks',
      'pantry',
      'preferences',
      'shopping_list',
      'timers',
      'units',
    ]);
    // Neighbours on at least two sides.
    final sides = {
      for (final t in ['steps', 'reviews', 'photos', 'comments'])
        if (cards[t]!.x >= hub.right)
          'right'
        else if (cards[t]!.right <= hub.x)
          'left'
        else
          'below',
    };
    expect(sides.length, greaterThanOrEqualTo(2));
    expect(hub.x, greaterThan(main.x));
    expect(hub.right, lessThan(main.right));
  });

  test('tables without joins sit within one card width of the main group', () {
    final widest = cards.values.map((b) => b.w).reduce(math.max);
    for (final t in layout.unjoined) {
      expect(
        cards[t]!.distanceTo(layout.mainGroup!),
        lessThanOrEqualTo(widest),
        reason: '$t ${cards[t]}',
      );
    }
  });

  test('the drawing is less than twice as wide as it is tall', () {
    final b = layout.bounds;
    expect(b.w / b.h, lessThan(2));
  });

  test('the same schema always gives the same layout', () {
    final again = SchemaLayout.of(hubSchema, links: hubLinks);
    expect(
      again.cards.map((k, v) => MapEntry(k, v.toString())),
      cards.map((k, v) => MapEntry(k, v.toString())),
    );
  });

  test('joins include foreign keys, links and the self-join', () {
    expect(
      layout.joins.map(
        (j) =>
            '${j.fromTable}.${j.fromColumn}->'
            '${j.toTable}.${j.toColumn}${j.declared ? '' : ' (link)'}',
      ),
      unorderedEquals([
        'steps.recipe_id->recipes.id',
        'reviews.recipe_id->recipes.id',
        'photos.recipe_id->recipes.id (link)',
        'comments.recipe_id->recipes.id (link)',
        'recipes.based_on_id->recipes.id (link)',
      ]),
    );
  });

  test('card rows carry short types and PK / FK / IDX badges', () {
    final rows = {for (final r in layout.rows['recipes']!) r.name: r};
    expect(rows['id']!.badges, ['PK']);
    expect(rows['id']!.type, 'int');
    expect(rows['based_on_id']!.badges, ['FK']);
    expect(rows['cuisine']!.badges, ['IDX']);
    expect(rows['cuisine']!.indexes, ['recipes_cuisine']);
    expect(SchemaLayout.shortType('VARCHAR(20)'), 'varchar');
    expect(SchemaLayout.shortType(''), 'any');
  });

  test('a schema without joins is one compact grid', () {
    final none = SchemaLayout.of(
      SchemaMap([
        for (final t in hubSchema.tables)
          SchemaTable(
            name: t.name,
            columns: t.columns,
            indexes: t.indexes,
            foreignKeys: const [],
          ),
      ]),
    );
    expect(none.mainGroup, isNull);
    expect(none.unjoined, hasLength(hubSchema.tables.length));
    final b = none.bounds;
    expect(b.w / b.h, lessThan(2.5));
  });
}
