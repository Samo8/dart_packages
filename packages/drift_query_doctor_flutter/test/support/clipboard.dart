import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Captures what the app copies; read it with [ClipboardSpy.text].
class ClipboardSpy {
  ClipboardSpy(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          text = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
  }

  /// The last text copied.
  String? text;
}
