# drift_query_doctor_flutter

An in-app viewer for [drift_query_doctor](https://pub.dev/packages/drift_query_doctor) in Flutter debug builds. See every drift statement as the app runs it, which ones scan whole tables or sort without an index, their plans, the line of code that ran them, and the `CREATE INDEX` that would fix them.

It adds nothing to release builds and has no plugin dependencies.

## Setup

```yaml
dependencies:
  drift_query_doctor_flutter: ^0.0.1
```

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

## Release builds

- `withQueryDoctorInspector()` returns the executor unchanged when asserts are off, in release and profile builds, like `withQueryDoctor()`.
- `QueryDoctorInspector.builder` returns the app unchanged unless `kDebugMode`. That is a constant, so the button and screens are left out of release builds.
- No plugins, so no native code is added to any build.

## Good to know

- Everything is kept in memory: up to 500 runs and 1000 distinct statements. "Clear" forgets them and makes the doctor check every statement again.
- With several databases, all feed the same inspector; the Tables tab shows the schema of the one attached last. Pass your own `QueryDoctorInspector` to `withQueryDoctorInspector` and `QueryDoctorOverlay` to keep them apart.
- Run times include the doctor's own `EXPLAIN QUERY PLAN` on a statement's first run, so the first run of each statement is a little slower than the rest.
- Plans depend on the data. A fresh database with a few rows can plan differently from a device with real data; see the [drift_query_doctor README](https://pub.dev/packages/drift_query_doctor).

## Example

[example/](example) is a small recipe app with a search that scans, a sort without an index, and an indexed lookup.
