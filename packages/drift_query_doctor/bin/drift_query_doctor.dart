import 'dart:async';
import 'dart:io';

import 'package:drift_query_doctor/src/cli/cli.dart';

Future<void> main(List<String> args) async {
  await runZonedGuarded(() async => exitCode = await runCli(args), (
    error,
    stack,
  ) {
    // The reader went away (`... | head`): stop quietly, like other CLIs.
    if (error is FileSystemException && error.osError?.errorCode == 32) {
      exit(exitCode);
    }
    stderr.writeln('$error\n$stack');
    exit(70);
  });
}
