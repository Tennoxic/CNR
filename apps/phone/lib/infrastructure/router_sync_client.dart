import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cnr_protocol/cnr_protocol.dart';

import '../domain/notification_scheduler.dart';
import '../domain/task.dart';
import '../domain/task_repository.dart';
import 'sync_store.dart';

class SyncResult {
  const SyncResult({
    required this.connected,
    required this.pulled,
    this.message,
    this.pendingCompletions = 0,
  });

  final bool connected;
  final int pulled;
  final String? message;
  final int pendingCompletions;

  bool get success => connected && message == null;
}

class RouterSyncException implements Exception {
  const RouterSyncException(
    this.message, {
    this.code,
    this.statusCode,
    this.retryable = false,
  });

  final String message;
  final String? code;
  final int? statusCode;
  final bool retryable;

  @override
  String toString() => message;
}

class RouterSyncClient {
  RouterSyncClient({
    required this.store,
    required this.repository,
    required this.scheduler,
  });

  final SyncStore store;
  final TaskRepository repository;
  final NotificationScheduler scheduler;

  Future<RouterConnection> pairFromQr({
    required String rawQr,
    required String name,
  }) async {
    final pairing = CnrPairingData.parse(rawQr);
    final deviceId = store.loadOrCreateDeviceId();
    final deviceName = name.trim().isEmpty ? 'CNR Phone' : name.trim();
    final body = await _postJson(
      endpoint: _endpoint(pairing.routerUrl, '/v1/pair'),
      payload: {
        'code': pairing.code,
        'device_id': deviceId,
        'name': deviceName,
      },
    );
    final connection = RouterConnection(
      routerUrl: pairing.routerUri.toString(),
      routerId: _requiredString(body, 'router_id'),
      deviceId: _requiredString(body, 'device_id'),
      deviceToken: _requiredString(body, 'device_token'),
      name: deviceName,
    );
    await store.saveConnection(connection);
    await store.saveCursor((body['cursor'] as String?) ?? 'cursor_000000');
    return connection;
  }

  Future<bool> ping() async {
    final connection = store.loadConnection();
    if (connection == null) return false;

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .getUrl(_endpoint(connection.routerUrl, '/health'))
          .timeout(const Duration(seconds: 8));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return false;
      }

      final decoded = jsonDecode(await response.transform(utf8.decoder).join());
      if (decoded is! Map) return false;
      return decoded['status'] == 'ok' && decoded['service'] == 'cnr-router';
    } on Object {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<SyncResult> sync() async {
    final connection = store.loadConnection();
    if (connection == null) {
      return const SyncResult(
        connected: false,
        pulled: 0,
        message: 'No Router is paired.',
      );
    }

    try {
      await _flushPendingCompletions();
      final pullBody = await _postJson(
        endpoint: _endpoint(connection.routerUrl, '/v1/sync'),
        payload: {
          'device_id': connection.deviceId,
          'device_token': connection.deviceToken,
          'cursor': store.loadCursor(),
        },
      );
      final changes = (pullBody['changes'] as List? ?? const [])
          .map(
            (item) => (item as Map).map(
              (key, value) => MapEntry(key.toString(), value),
            ),
          )
          .toList(growable: false);
      final localTasks = {
        for (final task in await repository.loadTasks()) task.id: task,
      };
      for (final change in changes) {
        if (change['entity'] != 'task' || change['action'] != 'upsert') {
          continue;
        }
        final payload = (change['payload']! as Map).map(
          (key, value) => MapEntry(key.toString(), value),
        );
        final remote = Task.fromJson(payload);
        final local = localTasks[remote.id];
        if (local == null || remote.version > local.version) {
          await repository.saveTask(remote);
          localTasks[remote.id] = remote;
        }
      }
      final nextCursor = _requiredString(pullBody, 'cursor');
      await store.saveCursor(nextCursor);
      final tasks = await repository.loadTasks();
      await scheduler.rescheduleAll(schedulableTasks(tasks));
      return SyncResult(
        connected: true,
        pulled: changes.length,
        pendingCompletions: store.loadPendingCompletions().length,
      );
    } on SocketException {
      return const SyncResult(
        connected: false,
        pulled: 0,
        message: 'Router is unavailable. Local reminders continue offline.',
      );
    } on HttpException {
      return const SyncResult(
        connected: false,
        pulled: 0,
        message: 'Router connection failed. Local reminders continue offline.',
      );
    } on TimeoutException {
      return const SyncResult(
        connected: false,
        pulled: 0,
        message:
            'Router connection timed out. Local reminders continue offline.',
      );
    } on RouterSyncException catch (error) {
      return SyncResult(connected: true, pulled: 0, message: error.message);
    }
  }

  Future<void> unpair() => store.clearConnection();

  Future<bool> queueCompletion(Task task) async {
    final completion = PendingTaskCompletion(
      taskId: task.id,
      operationId: 'phone-complete-${task.id}-v${task.version}',
      expectedVersion: task.version,
    );
    await store.enqueueCompletion(completion);
    await _flushPendingCompletions();
    return !store.hasPendingCompletion(completion.operationId);
  }

  Future<void> _flushPendingCompletions() async {
    final connection = store.loadConnection();
    if (connection == null) return;

    final pending = store.loadPendingCompletions();
    for (final completion in pending) {
      try {
        await _postJson(
          endpoint: _endpoint(
            connection.routerUrl,
            '/v1/tasks/${Uri.encodeComponent(completion.taskId)}/complete',
          ),
          payload: {
            'device_id': connection.deviceId,
            'device_token': connection.deviceToken,
            'operation_id': completion.operationId,
            'expected_version': completion.expectedVersion,
          },
        );
        await store.removeCompletion(completion.operationId);
      } on Object {
        return;
      }
    }
  }

  Future<Map<String, Object?>> _postJson({
    required Uri endpoint,
    required Map<String, Object?> payload,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client
          .postUrl(endpoint)
          .timeout(const Duration(seconds: 8));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.add(utf8.encode(jsonEncode(payload)));
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      final raw = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        throw const RouterSyncException('The Router returned invalid JSON.');
      }
      final body = decoded.map((key, value) => MapEntry(key.toString(), value));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        final error = body['error'];
        final errorMap = error is Map
            ? error.map((key, value) => MapEntry(key.toString(), value))
            : const <String, Object?>{};
        throw RouterSyncException(
          _errorMessage(body, 'The Router rejected the request.'),
          code: errorMap['code'] as String?,
          statusCode: response.statusCode,
          retryable: errorMap['retryable'] == true,
        );
      }
      return body;
    } finally {
      client.close(force: true);
    }
  }

  Uri _endpoint(String baseUrl, String path) {
    final base = CnrPairingData.normalizeRouterUri(Uri.parse(baseUrl));
    return base.replace(path: path, queryParameters: const {});
  }

  String _errorMessage(Map<String, Object?> body, String fallback) {
    final error = body['error'];
    if (error is Map && error['message'] is String) {
      return error['message']! as String;
    }
    return fallback;
  }

  String _requiredString(Map<String, Object?> body, String key) {
    final value = body[key];
    if (value is! String || value.isEmpty) {
      throw RouterSyncException('The Router response is missing $key.');
    }
    return value;
  }
}
