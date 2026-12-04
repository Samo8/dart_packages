/// Finds drift queries that scan whole tables, sort without an index or need
/// an automatic index, in debug builds and tests.
library;

export 'src/plan_analyzer.dart';
