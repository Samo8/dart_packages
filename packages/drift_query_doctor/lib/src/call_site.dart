/// [file] from the project root: `file:///…/app/lib/a.dart` -> `lib/a.dart`.
/// `package:` URIs are kept.
String shortFile(String file) {
  if (file.startsWith('package:')) return file;
  final m = RegExp(
    r'(?:^|/)((?:lib|test|integration_test)/.*)$',
  ).firstMatch(file);
  return m?.group(1) ?? file.split('/').last;
}

/// Whether [file] is a test file: under `test/` or `integration_test/`, or
/// named `*_test.dart`.
bool isTestFile(String file) {
  final short = shortFile(file);
  return RegExp(r'(^|/)(test|integration_test)/').hasMatch(short) ||
      short.endsWith('_test.dart');
}
