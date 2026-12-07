/// Finds drift queries that scan whole tables, sort without an index or need
/// an automatic index, in debug builds and tests.
library;

export 'src/baseline.dart';
export 'src/expect_no_full_scans.dart';
export 'src/plan_analyzer.dart';
export 'src/query_doctor.dart';
export 'src/query_doctor_report.dart';
export 'src/schema_map.dart';
export 'src/stream_trace.dart' show TracedStream;
export 'src/index_suggestion.dart';
