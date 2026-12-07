# dart_packages

Personal monorepo (pub workspace) of Dart and Flutter packages, hosted at `github.com/Samo8/dart_packages`.

- Git: commit as `Samo8` / `samodubovec@gmail.com` (set in this repo's local config). Push only to the personal GitHub remote, never to work remotes. Commit only when asked.
- Packages live in `packages/<name>`, each with `resolution: workspace`. Add new ones to `workspace:` in the root `pubspec.yaml`.
- Prefer pure Dart packages; use Flutter only when a package needs Flutter APIs.
- Run `flutter pub get` at the root (the workspace has a Flutter package, so plain `dart pub get` from a Dart-only SDK fails). Run `dart test` inside a pure Dart package and `flutter test` inside a Flutter one.
- Tool output meant for developers (reports, diagrams) should also be plain text that agents can read: Mermaid, JSON or Markdown.
- Each package's plan lives in `packages/<name>/doc/PLAN.md`.
