import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cnr_protocol/cnr_protocol.dart';
import 'package:cnr_router/cnr_router.dart';
import 'package:path/path.dart' as path;

Future<void> main(List<String> arguments) async {
  try {
    await _run(arguments);
  } on RouterServiceException catch (error) {
    _write({'status': 'error', 'success': false, 'error': _errorJson(error)});
    exitCode = 1;
  } on Object {
    _write({
      'status': 'error',
      'success': false,
      'error': {
        'code': 'internal_error',
        'message': 'The CLI could not complete the request.',
        'retryable': false,
      },
    });
    exitCode = 1;
  }
}

Future<void> _run(List<String> arguments) async {
  if (arguments.isEmpty ||
      arguments.contains('--help') ||
      arguments.contains('-h')) {
    _write({'usage': _usage()});
    return;
  }
  final group = arguments.first;
  final command = arguments.length > 1 ? arguments[1] : null;
  if (group == 'router' && command == 'ping') {
    final host = _option(arguments, '--host') ?? '127.0.0.1';
    final port = int.tryParse(_option(arguments, '--port') ?? '') ?? 39271;
    _write(await RouterProbe.ping(host: host, port: port));
    return;
  }
  final store = await RouterStore.open(_option(arguments, '--data'));
  final service = RouterService(store: store);
  await service.initialize();

  switch (group) {
    case 'doctor':
      _write(await service.doctor());
    case 'router':
      await _runRouter(service, command, arguments);
    case 'device':
      await _runDevice(service, command, arguments);
    case 'task':
      await _runTask(service, command, arguments);
    case 'sync':
      if (command != 'status') _usageError('Use `sync status`.');
      _write(await service.status());
    case 'export':
      _write(await service.exportState());
    default:
      _usageError('Unknown command: $group');
  }
}

Future<void> _runRouter(
  RouterService service,
  String? command,
  List<String> arguments,
) async {
  switch (command) {
    case 'status':
      _write(await service.status());
    case 'start':
      final server = RouterServer(service);
      final host = _option(arguments, '--host') ?? '127.0.0.1';
      final port = int.tryParse(_option(arguments, '--port') ?? '') ?? 39271;
      final signals = <Future<ProcessSignal>>[
        ProcessSignal.sigint.watch().first,
        ProcessSignal.sigterm.watch().first,
      ];
      final instance = await server.start(host: host, port: port);
      try {
        final pairing = await service.createPairingCode();
        final advertisedHost = await RouterServer.advertisedHost(
          bindHost: host,
          preferredHost: _option(arguments, '--advertise-host'),
        );
        final routerUri = Uri(
          scheme: 'http',
          host: advertisedHost,
          port: instance.port,
        );
        final qrPath =
            _option(arguments, '--qr-output') ??
            path.join(Directory.current.path, '.cnr', 'pairing.svg');
        await _writePairingQr(
          service: service,
          routerUrl: routerUri.toString(),
          pairing: pairing,
          outputPath: qrPath,
        );
        _write({
          'status': 'ready',
          'service': 'cnr-router',
          'host': instance.address.address,
          'advertised_host': advertisedHost,
          'router_url': routerUri.toString(),
          'port': instance.port,
          'router_id': service.routerId,
          'pairing_expires_at': pairing['expires_at'],
          'pairing_qr_path': qrPath,
          'transport': 'direct_lan',
        });
        await Future.any(signals);
      } finally {
        await server.stop();
      }
    default:
      _usageError('Use `router status` or `router start`.');
  }
}

Future<void> _runDevice(
  RouterService service,
  String? command,
  List<String> arguments,
) async {
  switch (command) {
    case 'list':
      _write({'devices': await service.listDevices()});
    case 'pair-code':
      final pairing = await service.createPairingCode();
      final routerUrl = _option(arguments, '--router-url');
      final qrPath = routerUrl == null
          ? null
          : _option(arguments, '--qr-output') ??
                path.join(Directory.current.path, '.cnr', 'pairing.svg');
      if (routerUrl != null && qrPath != null) {
        await _writePairingQr(
          service: service,
          routerUrl: routerUrl,
          pairing: pairing,
          outputPath: qrPath,
        );
      }
      _write({
        'router_id': pairing['router_id'],
        'expires_at': pairing['expires_at'],
        if (qrPath != null) 'pairing_qr_path': qrPath,
      });
    case 'revoke':
      final deviceId = _requiredOption(arguments, '--id');
      await service.revokeDevice(deviceId);
      _write({'status': 'revoked', 'device_id': deviceId});
    default:
      _usageError('Use `device list`, `device pair-code`, or `device revoke`.');
  }
}

Future<void> _runTask(
  RouterService service,
  String? command,
  List<String> arguments,
) async {
  switch (command) {
    case 'list':
      _write({'tasks': await service.listTasks()});
    case 'create':
      final payload = await _jsonOption(arguments);
      _write(
        CliOutput.success(
          response: await service.createTask(payload),
          action: 'created',
        ),
      );
    case 'update':
      final taskId = _requiredOption(arguments, '--id');
      final payload = await _jsonOption(arguments);
      _write(
        CliOutput.success(
          response: await service.updateTask(taskId, payload),
          action: 'updated',
        ),
      );
    case 'complete':
      final taskId = _requiredOption(arguments, '--id');
      _write(
        CliOutput.success(
          response: await service.completeTask(
            taskId,
            _actionPayload(arguments),
          ),
          action: 'completed',
        ),
      );
    case 'cancel':
      final taskId = _requiredOption(arguments, '--id');
      _write(
        CliOutput.success(
          response: await service.cancelTask(taskId, _actionPayload(arguments)),
          action: 'cancelled',
        ),
      );
    case 'snooze':
      final taskId = _requiredOption(arguments, '--id');
      final until = _requiredOption(arguments, '--until');
      final payload = _actionPayload(arguments)..['until'] = until;
      _write(
        CliOutput.success(
          response: await service.snoozeTask(taskId, payload),
          action: 'snoozed',
        ),
      );
    default:
      _usageError(
        'Use `task list`, `task create`, `task update`, `task complete`, `task snooze`, or `task cancel`.',
      );
  }
}

Map<String, Object?> _actionPayload(List<String> arguments) {
  final expectedVersionRaw = _option(arguments, '--expected-version');
  final expectedVersion = expectedVersionRaw == null
      ? null
      : int.tryParse(expectedVersionRaw);
  if (expectedVersionRaw != null && expectedVersion == null) {
    throw const RouterServiceException(
      'invalid_request',
      '--expected-version must be an integer.',
    );
  }
  return {
    'operation_id':
        _option(arguments, '--operation-id') ??
        'op_cli_${DateTime.now().microsecondsSinceEpoch}',
    if (expectedVersion != null) 'expected_version': expectedVersion,
  };
}

Future<Map<String, Object?>> _jsonOption(List<String> arguments) async {
  final raw = _option(arguments, '--json');
  if (raw == null) {
    throw const RouterServiceException(
      'invalid_request',
      'A JSON payload is required with --json.',
    );
  }
  late final Object? decoded;
  try {
    decoded = jsonDecode(raw);
  } on FormatException catch (error) {
    throw RouterServiceException('invalid_json', error.message);
  }
  if (decoded is! Map) {
    throw const RouterServiceException(
      'invalid_json',
      'The JSON payload must be an object.',
    );
  }
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

String? _option(List<String> arguments, String name) {
  final index = arguments.indexOf(name);
  if (index < 0 || index + 1 >= arguments.length) return null;
  return arguments[index + 1];
}

String _requiredOption(List<String> arguments, String name) {
  final value = _option(arguments, name);
  if (value == null || value.trim().isEmpty) {
    _usageError('$name is required.');
  }
  return value!;
}

void _usageError(String message) {
  throw RouterServiceException('invalid_request', message);
}

void _write(Object value) {
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(value));
}

Map<String, Object?> _errorJson(RouterServiceException error) => {
  'code': error.code,
  'message': error.message,
  'retryable': error.retryable,
};

String _usage() => '''CNR local Router CLI

Commands:
  cnr doctor [--data path]
  cnr router start [--host 127.0.0.1] [--port 39271] [--advertise-host IP] [--qr-output path]
  cnr router status
  cnr router ping [--data path] [--host 127.0.0.1] [--port 39271]
  cnr device list
  cnr device pair-code [--router-url URL] [--qr-output path]
  cnr device revoke --id <device-id>
  cnr task create --json <payload>
  cnr task list
  cnr task update --id <task-id> --json <payload>
  cnr task complete --id <task-id> [--operation-id <id>]
  cnr task snooze --id <task-id> --until <instant>
  cnr task cancel --id <task-id>
  cnr sync status
  cnr export
''';

Future<void> _writePairingQr({
  required RouterService service,
  required String routerUrl,
  required Map<String, Object?> pairing,
  required String outputPath,
}) async {
  final data = CnrPairingData(
    routerUrl: routerUrl,
    routerId: service.routerId,
    code: pairing['code']! as String,
  );
  await PairingQr.writeSvg(
    data: data.toUri().toString(),
    outputPath: outputPath,
  );
}
