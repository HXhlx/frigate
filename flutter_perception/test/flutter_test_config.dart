import 'dart:async';
import 'dart:ffi';

import 'package:sqlite3/open.dart';

// Test-only: pin Windows sqlite3 to winsqlite3.dll, the OS's own copy in System32, instead of relying on whatever app puts sqlite3.dll on PATH.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  open.overrideFor(
      OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
  await testMain();
}
