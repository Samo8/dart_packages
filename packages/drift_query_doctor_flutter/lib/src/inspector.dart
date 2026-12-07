import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:flutter/foundation.dart' show kDebugMode, visibleForTesting;
// Flutter's Baseline widget would clash with drift_query_doctor's.
import 'package:flutter/widgets.dart' hide Baseline;

import 'recorder.dart';
import 'store.dart';
import 'ui/overlay.dart';
import 'ui/query_doctor_screen.dart';

/// An `onShare` that also takes the rectangle of the button that was
/// tapped; see [QueryDoctorInspector.onShare].
typedef ShareWithOrigin =
    void Function(String fileName, String text, {Rect? origin});

/// The in-app viewer's state: the [store] that the database feeds and the
/// screens read, and how to read the schema.
///
/// Most apps use [instance], the default that
/// [QueryDoctorInspectorExecutor.withQueryDoctorInspector] and the UI
/// share, so nothing has to be passed between them.
class QueryDoctorInspector {
  /// An inspector with its own [store].
  QueryDoctorInspector({InspectorStore? store, this.onShare})
    : store = store ?? InspectorStore() {
    this.store.onClear = () => _doctor?.reset();
  }

  /// Issues accepted for this session, or loaded from a baseline file;
  /// see [InspectorStore.baseline].
  ///
  /// To load a file the CLI or the export menu wrote, see [loadBaseline].
  Baseline get baseline => store.baseline;
  set baseline(Baseline value) => store.baseline = value;

  /// Sets [baseline] from the text of a baseline file, as written by the
  /// export menu or `drift_query_doctor report --update-baseline`:
  ///
  /// ```dart
  /// QueryDoctorInspector.instance.loadBaseline(
  ///   await rootBundle.loadString('query_doctor_baseline.json'),
  /// );
  /// ```
  ///
  /// Throws a [FormatException] for text that is not a baseline.
  void loadBaseline(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! Map<String, Object?>) {
      throw const FormatException('A baseline is a JSON object');
    }
    baseline = Baseline.fromJson(decoded);
  }

  /// [baseline] as the text of a baseline file, for `--baseline`.
  String baselineJson() =>
      '${const JsonEncoder.withIndent('  ').convert(baseline.toJson())}\n';

  /// The default inspector.
  static final instance = QueryDoctorInspector();

  /// Set by [enableOutsideDebug]. Only that method creates it, so a build
  /// that never calls it leaves the inspector's code out.
  static _OutsideDebug? _outsideDebug;

  /// Lets the inspector run in profile and release builds too, e.g. an
  /// internal build with a developer menu. Call it before the database is
  /// opened, only in builds meant for developers.
  ///
  /// Off by default: without this call, debug builds behave as before and
  /// other builds leave the inspector out. With it, the inspector's code
  /// ships in that build, and every distinct statement is explained once on
  /// its first run.
  static void enableOutsideDebug() => _outsideDebug ??= const _OutsideDebug();

  /// Whether the inspector runs in this build: in debug builds, or after
  /// [enableOutsideDebug]. Use it to show or hide a developer-menu entry.
  static bool get isEnabled => kDebugMode || _outsideDebug != null;

  /// Undoes [enableOutsideDebug], for tests.
  @visibleForTesting
  static void resetOutsideDebug() => _outsideDebug = null;

  /// For `MaterialApp(builder: QueryDoctorInspector.builder)`: puts the
  /// inspector's button over the app, for [instance]. Returns [child]
  /// unchanged unless [isEnabled]; in release and profile builds without
  /// [enableOutsideDebug], the overlay's code is left out of the build.
  ///
  /// When the app already has a `builder`, wrap its result in a
  /// [QueryDoctorOverlay] under `if (QueryDoctorInspector.isEnabled)`
  /// instead.
  static Widget builder(BuildContext context, Widget? child) {
    final app = child ?? const SizedBox.shrink();
    if (kDebugMode) return QueryDoctorOverlay(child: app);
    return _outsideDebug?.overlay(app) ?? app;
  }

  /// Opens the inspector's home screen ([QueryDoctorScreen], route name
  /// `query_doctor`) on the root navigator, or on the nearest one when
  /// [rootNavigator] is false. Use it from your own developer menu, without
  /// the floating button. Does nothing unless [isEnabled].
  static Future<void> show(
    BuildContext context, {
    bool rootNavigator = true,
    QueryDoctorInspector? inspector,
  }) async {
    final navigator = Navigator.of(context, rootNavigator: rootNavigator);
    if (kDebugMode) {
      await navigator.push<void>(queryDoctorRoute(inspector));
    } else {
      await _outsideDebug?.show(navigator, inspector);
    }
  }

  /// Statements and runs seen so far.
  final InspectorStore store;

  /// Called by the export menu and a statement's share button with a file
  /// name, such as `query_doctor.md`, and its text. Without it, exports go
  /// to the clipboard. Connect it to a share sheet, e.g. `share_plus`.
  ///
  /// A function that also takes `{Rect? origin}` ([ShareWithOrigin]) gets
  /// the button's rectangle, for `sharePositionOrigin`: iPad share sheets
  /// need one. A two-argument function works as before.
  void Function(String fileName, String text)? onShare;

  static const _ownFrames = 'package:drift_query_doctor_flutter/';

  QueryDoctor? _doctor;
  Set<String> _allowTables = const {};

  /// The `allowTables` of the attached database's options: tables that may
  /// be scanned, never given a suggested index.
  Set<String> get allowTables => _allowTables;
  QueryExecutor? _executor;

  /// Whether a database is attached.
  bool get isAttached => _executor != null;

  /// Wraps [executor] with a doctor that reports to [store], and a recorder
  /// that times every run. The last database attached is the one whose
  /// schema [readSchema] reads.
  ///
  /// [options] are kept: their `onIssue` and `onQuery` still run, and
  /// issues are still printed when no `onIssue` is set.
  QueryExecutor attach(
    QueryExecutor executor, [
    QueryDoctorOptions options = const QueryDoctorOptions(),
  ]) {
    final userOnQuery = options.onQuery;
    final doctor = QueryDoctor(
      options.copyWith(
        // The recorder's frames sit between the app and the doctor.
        skipFrames: [...options.skipFrames, _ownFrames],
        onQuery: (report) {
          store.addReport(report);
          userOnQuery?.call(report);
        },
      ),
    );
    final checked = executor.interceptWith(doctor);
    _doctor = doctor;
    _allowTables = options.allowTables;
    _executor = checked;
    return checked.interceptWith(RunRecorder(store));
  }

  /// A report on everything recorded, against [schema]: what the table
  /// views and exports show.
  QueryDoctorReport report({
    SchemaMap schema = const SchemaMap([]),
    bool includeTests = false,
  }) => store.report(
    schema: schema,
    includeTests: includeTests,
    allowTables: allowTables,
  );

  /// Reads the attached database's schema: tables, columns, indexes and
  /// foreign keys. Empty when no database is attached. Its statements are
  /// neither checked nor recorded.
  Future<SchemaMap> readSchema() async {
    final executor = _executor;
    if (executor == null) return const SchemaMap([]);
    return QueryDoctor.unchecked(() => SchemaMap.readWith(executor.runSelect));
  }
}

/// Attaches the in-app viewer to an executor.
extension QueryDoctorInspectorExecutor on QueryExecutor {
  /// Like `withQueryDoctor()`, and also feeds [QueryDoctorInspector]: the
  /// [inspector] given, or [QueryDoctorInspector.instance]. Returns this
  /// executor unchanged in release and profile builds, unless the app
  /// called [QueryDoctorInspector.enableOutsideDebug] first.
  ///
  /// ```dart
  /// MyDatabase(NativeDatabase.memory().withQueryDoctorInspector());
  /// ```
  QueryExecutor withQueryDoctorInspector([
    QueryDoctorOptions options = const QueryDoctorOptions(),
    QueryDoctorInspector? inspector,
  ]) =>
      // kDebugMode is a constant, so release and profile builds leave the
      // inspector out entirely.
      kDebugMode
      ? attachInspector(
          this,
          options,
          inspector ?? QueryDoctorInspector.instance,
          enabled: queryDoctorEnabled,
        )
      : QueryDoctorInspector._outsideDebug?.attach(
              this,
              options,
              inspector ?? QueryDoctorInspector.instance,
            ) ??
            this;
}

/// What [QueryDoctorInspectorExecutor.withQueryDoctorInspector] does, with
/// [enabled] passed in so tests can check the release path.
@visibleForTesting
QueryExecutor attachInspector(
  QueryExecutor executor,
  QueryDoctorOptions options,
  QueryDoctorInspector inspector, {
  required bool enabled,
}) => enabled ? inspector.attach(executor, options) : executor;

/// The inspector outside debug builds, after
/// [QueryDoctorInspector.enableOutsideDebug].
class _OutsideDebug {
  const _OutsideDebug();

  QueryExecutor attach(
    QueryExecutor executor,
    QueryDoctorOptions options,
    QueryDoctorInspector inspector,
  ) => inspector.attach(executor, options);

  Widget overlay(Widget app) => QueryDoctorOverlay(child: app);

  Future<void> show(
    NavigatorState navigator,
    QueryDoctorInspector? inspector,
  ) => navigator.push(queryDoctorRoute(inspector));
}
