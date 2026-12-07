# dart_packages

Dart and Flutter packages by Samo8, in one [pub workspace](https://dart.dev/tools/pub/workspaces).

| Package | What it does |
|---|---|
| [drift_query_doctor](packages/drift_query_doctor) | Finds slow drift queries (full scans, temp sorts) in debug builds and tests, and maps the schema. |
| [drift_query_doctor_flutter](packages/drift_query_doctor_flutter) | In-app viewer for drift_query_doctor in Flutter debug builds. Work in progress. |

```sh
flutter pub get       # resolves every package
cd packages/<name> && dart test   # flutter test for Flutter packages
```
