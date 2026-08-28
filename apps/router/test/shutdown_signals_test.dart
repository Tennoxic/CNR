import 'dart:io';

import 'package:cnr_router/cnr_router.dart';
import 'package:test/test.dart';

void main() {
  test('uses only SIGINT on Windows', () {
    expect(
      routerShutdownSignals(isWindows: true),
      orderedEquals(<ProcessSignal>[ProcessSignal.sigint]),
    );
  });

  test('uses SIGINT and SIGTERM on POSIX hosts', () {
    expect(
      routerShutdownSignals(isWindows: false),
      orderedEquals(<ProcessSignal>[
        ProcessSignal.sigint,
        ProcessSignal.sigterm,
      ]),
    );
  });
}
