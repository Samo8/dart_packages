/// Collects reports from every test file of a run into one directory.
///
/// Uses `dart:io`, so it is a separate library from
/// `package:drift_query_doctor/drift_query_doctor.dart`, which also runs on
/// the web.
library;

export 'src/collector.dart';
