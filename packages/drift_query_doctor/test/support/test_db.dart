import 'package:drift/drift.dart';

part 'test_db.g.dart';

/// Indexed on `category`, not on `title`.
@TableIndex(name: 'items_category', columns: {#category})
class Items extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get category => text()();
  TextColumn get title => text()();
}

/// No index on `itemId`.
class Tags extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get itemId => integer().references(Items, #id)();
  TextColumn get label => text()();
}

/// A small lookup table that is fine to scan.
class Statuses extends Table {
  TextColumn get code => text()();
  TextColumn get name => text()();

  @override
  Set<Column> get primaryKey => {code};
}

@DriftDatabase(tables: [Items, Tags, Statuses])
class TestDb extends _$TestDb {
  TestDb(super.e);

  @override
  int get schemaVersion => 1;
}
