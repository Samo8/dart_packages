/// An in-app viewer for `drift_query_doctor` in Flutter debug builds.
///
/// Work in progress; see `doc/PLAN.md`.
library;

export 'package:drift_query_doctor/drift_query_doctor.dart'
    show QueryDoctorOptions, queryDoctorEnabled;

export 'src/export.dart';
export 'src/inspector.dart' hide attachInspector;
export 'src/store.dart';
export 'src/ui/overlay.dart';
