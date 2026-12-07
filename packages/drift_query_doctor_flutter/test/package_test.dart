import 'package:drift_query_doctor_flutter/drift_query_doctor_flutter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the core package resolves through the workspace', () {
    expect(queryDoctorEnabled, isTrue);
    expect(
      const QueryDoctorOptions().copyWith(checkWrites: false).checkWrites,
      isFalse,
    );
  });
}
