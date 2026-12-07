import 'package:drift_query_doctor/drift_query_doctor.dart';
import 'package:test/test.dart';

void main() {
  group('QueryDoctorOptions.copyWith', () {
    void onIssue(QueryReport _) {}
    void onQuery(QueryReport _) {}

    final original = QueryDoctorOptions(
      checks: const {IssueKind.fullScan},
      allowTables: const {'units'},
      checkWrites: false,
      callSitePackage: 'recipes_app',
      skipFrames: const ['test/helpers/'],
      onIssue: onIssue,
      onQuery: onQuery,
    );

    test('keeps every field when nothing is passed', () {
      final copy = original.copyWith();
      expect(copy.checks, original.checks);
      expect(copy.allowTables, original.allowTables);
      expect(copy.checkWrites, original.checkWrites);
      expect(copy.callSitePackage, original.callSitePackage);
      expect(copy.skipFrames, original.skipFrames);
      expect(copy.onIssue, same(original.onIssue));
      expect(copy.onQuery, same(original.onQuery));
    });

    test('replaces only the fields passed', () {
      void other(QueryReport _) {}
      final copy = original.copyWith(allowTables: {'pantry'}, onQuery: other);
      expect(copy.allowTables, {'pantry'});
      expect(copy.onQuery, same(other));
      expect(copy.checks, original.checks);
      expect(copy.checkWrites, isFalse);
      expect(copy.callSitePackage, 'recipes_app');
      expect(copy.skipFrames, original.skipFrames);
      expect(copy.onIssue, same(original.onIssue));
    });

    test('replaces every field', () {
      void issue(QueryReport _) {}
      void query(QueryReport _) {}
      final copy = const QueryDoctorOptions().copyWith(
        checks: {IssueKind.tempBTree},
        allowTables: {'steps'},
        checkWrites: false,
        callSitePackage: 'cookbook',
        skipFrames: ['lib/db/'],
        onIssue: issue,
        onQuery: query,
      );
      expect(copy.checks, {IssueKind.tempBTree});
      expect(copy.allowTables, {'steps'});
      expect(copy.checkWrites, isFalse);
      expect(copy.callSitePackage, 'cookbook');
      expect(copy.skipFrames, ['lib/db/']);
      expect(copy.onIssue, same(issue));
      expect(copy.onQuery, same(query));
    });
  });

  test('queryDoctorEnabled is true with asserts on, as under dart test', () {
    expect(queryDoctorEnabled, isTrue);
  });
}
