import 'dart:io';

/// Returns the process signals supported by the current Router host.
///
/// Windows Dart processes support SIGINT here, but subscribing to SIGTERM
/// raises an unsupported-operation error before the Router can start.
List<ProcessSignal> routerShutdownSignals({bool? isWindows}) {
  final runningOnWindows = isWindows ?? Platform.isWindows;
  return <ProcessSignal>[
    ProcessSignal.sigint,
    if (!runningOnWindows) ProcessSignal.sigterm,
  ];
}
