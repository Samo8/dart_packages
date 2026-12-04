import 'package:drift/drift.dart';

import '../test_db.dart';

/// A helper that only runs a query for its caller, like a shared test
/// helper that opens and seeds a database. `skipFrames` can skip it.
Future<void> countItems(TestDb db) async {
  await db
      .customSelect(
        'SELECT count(*) FROM items WHERE title = ?',
        variables: [const Variable('x')],
      )
      .get();
}
