# drift_query_doctor_flutter

An in-app viewer for [drift_query_doctor](https://pub.dev/packages/drift_query_doctor) in Flutter debug builds. See every drift statement as the app runs it, which ones scan whole tables or sort without an index, their plans, the line of code that ran them, and the `CREATE INDEX` that would fix them.

It adds nothing to release builds and has no plugin dependencies.

## Install

```yaml
dependencies:
  drift_query_doctor_flutter: ^0.0.1
```

Or from git, before a release or to try `main`:

```yaml
dependencies:
  drift_query_doctor_flutter:
    git:
      url: https://github.com/Samo8/dart_packages
      path: packages/drift_query_doctor_flutter
```

A `path:` to a local checkout works the same way. Either way it uses `drift_query_doctor` 0.0.2 or later from pub.dev, and no `dependency_overrides` are needed. If your app also lists `drift_query_doctor` itself, e.g. in `dev_dependencies` for `expectNoFullScans`, use `^0.0.2`: `^0.0.1` means `>=0.0.1 <0.0.2` and conflicts.

## Setup

Two lines:

```dart
// 1. Where the database is opened, instead of withQueryDoctor():
final db = MyDatabase(
  NativeDatabase.createInBackground(file).withQueryDoctorInspector(),
);

// 2. In the app:
MaterialApp(
  builder: QueryDoctorInspector.builder,
  home: const HomeScreen(),
);
```

A round button now floats over the app, with a badge counting statements that have issues. Drag it anywhere; long-press to hide it until the next restart. Tap it to open the inspector.

`withQueryDoctorInspector` takes the same `QueryDoctorOptions` as `withQueryDoctor`, e.g. `callSitePackage: 'my_app'` or `allowTables`. Your own `onIssue` and `onQuery` still run, and issues are still printed when you set no `onIssue`.

If the app already has a `builder`, wrap its result instead:

```dart
builder: (context, child) {
  final app = MyWrapper(child: child!);
  return kDebugMode ? QueryDoctorOverlay(child: app) : app;
},
```

## Open it from your own developer menu

Skip the floating button and open the inspector from a menu entry, next to other debug tools:

```dart
// Pushes it on the root navigator; rootNavigator: false uses the nearest.
QueryDoctorInspector.show(context);

// Or push the screen yourself.
Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => const QueryDoctorScreen()),
);
```

`show` does nothing in release and profile builds. Show the menu entry only when `QueryDoctorInspector.isEnabled`.

## What you see

- **Statements**: each distinct statement once, those with issues first, with issue kinds, tables, run count and slowest run. Filter by issue kind, table, or app vs. test code, and search SQL, tables and call sites. "Issues only" is on by default; turn it off to see clean statements and `INSERT`s too.
- **Runs**: the last 500 runs, newest first, with time, row count, duration and errors.
- **Tables**: every table in the schema, with how many statements have issues on it, and which ones no statement read ("not checked") or only wrote to ("only written").
- **Statement detail**: the SQL, the plan tree with the problem rows marked, the call site, what each issue means, suggested indexes, and timings. Copy any of them.
- **Table detail**: columns (primary key, boolean, foreign keys), indexes, tables that reference it, the statements that use it, and its suggested indexes.

## Export and share

The export button gives the full report as Markdown, JSON or the HTML diagram page that the `drift_query_doctor` CLI writes. The share button on a statement gives that statement as Markdown. All of them are plain text that a developer or an AI agent can read.

By default they go to the clipboard, so the package needs no plugins. To use a share sheet instead, connect `onShare`, e.g. to [share_plus](https://pub.dev/packages/share_plus) in your app:

```dart
import 'dart:convert';

import 'package:share_plus/share_plus.dart';

QueryDoctorInspector.instance.onShare = (fileName, text) =>
    SharePlus.instance.share(
      ShareParams(
        files: [XFile.fromData(utf8.encode(text), mimeType: 'text/plain')],
        fileNameOverrides: [fileName],
      ),
    );
```

Open the HTML file in a desktop browser: it works offline from `file://`.

## What is stored

Only what the doctor sees in the SQL text: statements with `?` placeholders, plans, tables, call sites, run times and row counts. Argument values are never stored, so the data your app reads and writes stays out of the inspector and its exports.

A failed run keeps its error's type, sqlite result code and the first line of its message, with quoted text replaced by `'…'`, e.g. `SqliteException(2067): UNIQUE constraint failed: recipes.title`. Full error texts can quote values (sqlite lists a statement's parameters), so the rest is dropped.

## Release builds

- `withQueryDoctorInspector()` returns the executor unchanged when asserts are off, in release and profile builds, like `withQueryDoctor()`.
- `QueryDoctorInspector.builder` returns the app unchanged unless `kDebugMode`. That is a constant, so the button and screens are left out of release builds.
- No plugins, so no native code is added to any build.

### Internal builds

To use the inspector in a profile or release build meant for developers, e.g. an internal build with a developer menu, opt in before the database is opened:

```dart
void main() {
  if (const bool.fromEnvironment('INTERNAL_BUILD')) {
    QueryDoctorInspector.enableOutsideDebug();
  }
  runApp(const MyApp());
}
```

Then `withQueryDoctorInspector`, `builder` and `show` work as in debug. The inspector's code ships in that build, and each distinct statement is explained once on its first run. Builds that never call it are unchanged: the inspector is left out.

## Good to know

- Everything is kept in memory: up to 500 runs and 1000 distinct statements. "Clear" forgets them and makes the doctor check every statement again.
- With several databases, all feed the same inspector; the Tables tab shows the schema of the one attached last. Pass your own `QueryDoctorInspector` to `withQueryDoctorInspector` and `QueryDoctorOverlay` to keep them apart.
- Run times include the doctor's own `EXPLAIN QUERY PLAN` on a statement's first run, so the first run of each statement is a little slower than the rest.
- Plans depend on the data. A fresh database with a few rows can plan differently from a device with real data; see the [drift_query_doctor README](https://pub.dev/packages/drift_query_doctor).

## Example

[example/](example) is a small recipe app with a search that scans, a sort without an index, and an indexed lookup.
