/// An in-app viewer for `drift_query_doctor` in Flutter debug builds.
///
/// ```dart
/// MyDatabase(NativeDatabase.memory().withQueryDoctorInspector());
/// MaterialApp(builder: QueryDoctorInspector.builder, home: const Home());
/// ```
library;

export 'package:drift_query_doctor/drift_query_doctor.dart'
    show QueryDoctorOptions, TracedStream, queryDoctorEnabled;

export 'src/export.dart';
export 'src/inspector.dart' hide attachInspector;
export 'src/store.dart';
export 'src/ui/overlay.dart';
export 'src/ui/query_doctor_screen.dart' show QueryDoctorScreen;
