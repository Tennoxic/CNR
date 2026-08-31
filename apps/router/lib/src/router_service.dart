import 'package:cnr_protocol/cnr_protocol.dart';

import 'ids.dart' as ids;
import 'store.dart';

class RouterServiceException implements Exception {
  const RouterServiceException(
    this.code,
    this.message, {
    this.retryable = false,
  });

  final String code;
  final String message;
  final bool retryable;

  @override
  String toString() => '$code: $message';
}

class RouterService {
  RouterService({required this.store, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final RouterStore store;
  final DateTime Function() _now;
  late RouterState _state;
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _state = await store.read() ?? RouterState.empty(ids.createId('router'));
    _initialized = true;
    await _save();
  }

  Future<void> refresh() async {
    await _ready();
    final latest = await store.read();
    if (latest != null) _state = latest;
  }

  String get routerId => _state.routerId;

  Future<Map<String, Object?>> health() async {
    await _ready();
    return {
      'status': 'ok',
      'service': 'cnr-router',
      'protocol_version': 1,
      'router_id': _state.routerId,
      'transport': 'direct_lan',
      'database': 'ready',
      'paired_devices': _activeDevices.length,
      'tasks': _state.tasks.length,
    };
  }

  Future<Map<String, Object?>> status() async {
    await _ready();
    return {
      ...await health(),
      'cursor': _cursorValue(_state.cursor),
      'store_path': store.file.path,
      'pending_pairings': _state.pairingRequests.values
          .where((request) => !request.expiredAt(_now()))
          .length,
      'events': _state.events.length,
    };
  }

  Future<Map<String, Object?>> createPairingCode() async {
    await _ready();
    _removeExpiredPairings();
    final code = createPairingCodeValue();
    _state.pairingRequests[code] = PairingRequest(
      code: code,
      expiresAt: _now().add(const Duration(minutes: 5)),
    );
    await _save();
    return {
      'router_id': _state.routerId,
      'code': code,
      'expires_at': _state.pairingRequests[code]!.expiresAt
          .toUtc()
          .toIso8601String(),
    };
  }

  Future<Map<String, Object?>> completePairing(
    Map<String, Object?> request,
  ) async {
    await _ready();
    final code = _requiredString(request, 'code');
    final pairing = _state.pairingRequests[code];
    if (pairing == null || pairing.expiredAt(_now())) {
      _state.pairingRequests.remove(code);
      await _save();
      throw const RouterServiceException(
        'invalid_pairing_code',
        'The pairing code is missing or expired.',
      );
    }
    final deviceId = _requiredString(request, 'device_id');
    final name = _requiredString(request, 'name');
    final token = ids.createToken();
    final now = _now();
    final device = DeviceRecord(
      id: deviceId,
      name: name,
      tokenHash: ids.hashToken(token),
      createdAt: now,
      lastSeenAt: now,
    );
    _state.devices[deviceId] = device;
    _state.pairingRequests.remove(code);
    await _save();
    return {
      'router_id': _state.routerId,
      'protocol_version': 1,
      'device_id': deviceId,
      'device_token': token,
      'cursor': device.cursor,
    };
  }

  Future<List<Map<String, Object?>>> listDevices() async {
    await _ready();
    return _state.devices.values.map(_publicDevice).toList(growable: false);
  }

  Future<void> revokeDevice(String deviceId) async {
    await _ready();
    final device = _state.devices[deviceId];
    if (device == null) {
      throw const RouterServiceException('not_found', 'Device was not found.');
    }
    _state.devices[deviceId] = device.copyWith(revokedAt: _now());
    await _save();
  }

  Future<List<Map<String, Object?>>> listTasks({TaskStatus? status}) async {
    await _ready();
    return _state.tasks.values
        .where((task) => status == null || task.status == status)
        .map((task) => task.toJson())
        .toList(growable: false);
  }

  Future<Map<String, Object?>> createTask(Map<String, Object?> request) async {
    await _ready();
    final operationId = _requiredString(request, 'operation_id');
    final existing = _state.operations[operationId];
    if (existing != null) return existing;

    final title = _requiredString(request, 'title').trim();
    if (title.isEmpty) {
      throw const RouterServiceException(
        'invalid_task',
        'A task title is required.',
      );
    }
    final schedules = _parseSchedules(request['schedules']);
    final now = _now();
    final task = Task(
      id: (request['id'] as String?)?.trim().isNotEmpty == true
          ? request['id']! as String
          : ids.createId('task'),
      title: title,
      body: (request['body'] as String?)?.trim() ?? '',
      status: TaskStatus.pending,
      priority: taskPriorityFromValue(request['priority'] as String?),
      source: taskSourceFromValue(request['source'] as String?),
      createdAt: now,
      updatedAt: now,
      schedules: schedules,
      metadata: _parseMetadata(request['metadata']),
      queueId: _parseOptionalString(request['queue_id'], 'queue_id'),
      queuePosition: _parseOptionalInt(
        request['queue_position'],
        'queue_position',
      ),
      availableAt: _parseOptionalDateTime(
        request['available_at'],
        'available_at',
      ),
    );
    _validateTaskForCreation(task);
    _state.tasks[task.id] = task;
    final response = _mutationResponse(
      state: _deliveryState,
      task: task,
      operationId: operationId,
    );
    _state.operations[operationId] = response;
    _appendEvent(task, 'upsert');
    await _save();
    return response;
  }

  Future<Map<String, Object?>> updateTask(
    String taskId,
    Map<String, Object?> request,
  ) async {
    await _ready();
    final operationId = _requiredString(request, 'operation_id');
    final existingOperation = _state.operations[operationId];
    if (existingOperation != null) return existingOperation;
    final task = _taskOrThrow(taskId);
    _checkExpectedVersion(task, request['expected_version']);
    final updated = task.copyWith(
      title: request.containsKey('title')
          ? _requiredString(request, 'title').trim()
          : null,
      body: request.containsKey('body')
          ? (request['body'] as String?) ?? ''
          : null,
      priority: request.containsKey('priority')
          ? taskPriorityFromValue(request['priority'] as String?)
          : null,
      source: request.containsKey('source')
          ? taskSourceFromValue(request['source'] as String?)
          : null,
      schedules: request.containsKey('schedules')
          ? _parseSchedules(request['schedules'])
          : null,
      metadata: request.containsKey('metadata')
          ? _parseMetadata(request['metadata'])
          : null,
      updatedAt: _now(),
      version: task.version + 1,
    );
    _validateTaskForCreation(updated);
    _state.tasks[taskId] = updated;
    final response = _mutationResponse(
      state: _deliveryState,
      task: updated,
      operationId: operationId,
    );
    _state.operations[operationId] = response;
    _appendEvent(updated, 'upsert');
    await _save();
    return response;
  }

  Future<Map<String, Object?>> completeTask(
    String taskId,
    Map<String, Object?> request,
  ) {
    return _changeStatus(taskId, request, TaskStatus.completed);
  }

  Future<Map<String, Object?>> completeTaskFromDevice(
    String taskId,
    Map<String, Object?> request,
  ) async {
    await _ready();
    final deviceId = _requiredString(request, 'device_id');
    final deviceToken = _requiredString(request, 'device_token');
    final device = _authorizedDevice(deviceId, deviceToken);
    _state.devices[deviceId] = device.copyWith(lastSeenAt: _now());
    await _save();
    return completeTask(taskId, request);
  }

  Future<Map<String, Object?>> cancelTask(
    String taskId,
    Map<String, Object?> request,
  ) {
    return _changeStatus(taskId, request, TaskStatus.cancelled);
  }

  Future<Map<String, Object?>> snoozeTask(
    String taskId,
    Map<String, Object?> request,
  ) async {
    await _ready();
    final operationId = _requiredString(request, 'operation_id');
    final existingOperation = _state.operations[operationId];
    if (existingOperation != null) return existingOperation;
    final task = _taskOrThrow(taskId);
    _checkExpectedVersion(task, request['expected_version']);
    if (task.queueId != null &&
        !isQueueTaskActive(task, _state.tasks.values, from: _now())) {
      throw const RouterServiceException(
        'queue_blocked',
        'Only the active queue task can be changed.',
      );
    }
    final untilRaw = _requiredString(request, 'until');
    final until = DateTime.parse(untilRaw).toLocal();
    if (!until.isAfter(_now())) {
      throw const RouterServiceException(
        'invalid_schedule',
        'Snooze time must be in the future.',
      );
    }
    final schedule = TaskSchedule(
      id: ids.createId('schedule'),
      kind: ScheduleKind.once,
      at: until,
      timezone: (request['timezone'] as String?) ?? 'local',
    );
    final schedules = task.queueId == null
        ? [schedule]
        : [
            ...task.schedules.where((item) => item.kind != ScheduleKind.once),
            schedule,
          ];
    final updated = task.copyWith(
      status: TaskStatus.snoozed,
      schedules: schedules,
      clearCompletedAt: true,
      updatedAt: _now(),
      version: task.version + 1,
    );
    _state.tasks[taskId] = updated;
    final response = _mutationResponse(
      state: _deliveryState,
      task: updated,
      operationId: operationId,
    );
    _state.operations[operationId] = response;
    _appendEvent(updated, 'upsert');
    await _save();
    return response;
  }

  Future<Map<String, Object?>> pullSync({
    required String deviceId,
    required String cursor,
    String? deviceToken,
  }) async {
    await _ready();
    final device = _authorizedDevice(deviceId, deviceToken);
    if (deviceToken != null) {
      _state.devices[deviceId] = device.copyWith(lastSeenAt: _now());
      await _save();
    }
    final from = _parseCursor(cursor);
    if (from > _state.cursor) {
      throw const RouterServiceException(
        'sync_cursor_invalid',
        'The requested sync cursor is ahead of the Router.',
      );
    }
    final changes = _state.events
        .where((event) {
          final number = _parseCursor(event.cursor);
          return number > from;
        })
        .take(100)
        .map(
          (event) => {
            'cursor': event.cursor,
            'entity': event.entity,
            'action': event.action,
            'id': event.id,
            'version': event.version,
            'payload': event.payload,
          },
        )
        .toList(growable: false);
    final last = changes.isEmpty ? cursor : changes.last['cursor']! as String;
    return {
      'protocol_version': 1,
      'cursor': last,
      'has_more': _parseCursor(last) < _state.cursor,
      'changes': changes,
      'server_time': _now().toUtc().toIso8601String(),
    };
  }

  Future<Map<String, Object?>> doctor() async {
    await _ready();
    final checks = <String, Map<String, Object?>>{
      'store': {'status': 'ok', 'path': store.file.path},
      'protocol': {'status': 'ok', 'version': 1},
      'router_id': {'status': 'ok', 'value': _state.routerId},
      'devices': {'status': 'ok', 'count': _activeDevices.length},
    };
    return {'status': 'ok', 'service': 'cnr-router', 'checks': checks};
  }

  Future<Map<String, Object?>> exportState() async {
    await _ready();
    return {
      'protocol_version': 1,
      'router_id': _state.routerId,
      'tasks': _state.tasks.values.map((task) => task.toJson()).toList(),
      'devices': _state.devices.values.map(_publicDevice).toList(),
      'cursor': _cursorValue(_state.cursor),
    };
  }

  String createPairingCodeValue() => ids.createPairingCode();

  DeviceRecord authorizeToken(String token) {
    final hash = ids.hashToken(token);
    for (final device in _activeDevices) {
      if (device.tokenHash == hash) return device;
    }
    throw const RouterServiceException(
      'unauthorized',
      'The device token is invalid or revoked.',
    );
  }

  Future<Map<String, Object?>> _changeStatus(
    String taskId,
    Map<String, Object?> request,
    TaskStatus status,
  ) async {
    await _ready();
    final operationId = _requiredString(request, 'operation_id');
    final existingOperation = _state.operations[operationId];
    if (existingOperation != null) return existingOperation;
    final task = _taskOrThrow(taskId);
    _checkExpectedVersion(task, request['expected_version']);
    if (task.queueId != null &&
        !isQueueTaskActive(task, _state.tasks.values, from: _now())) {
      throw const RouterServiceException(
        'queue_blocked',
        'Only the active queue task can be changed.',
      );
    }
    final now = _now();
    final updated = task.copyWith(
      status: status,
      updatedAt: now,
      completedAt: status == TaskStatus.completed ? now : null,
      clearCompletedAt: status != TaskStatus.completed,
      schedules: _disableSchedules(task.schedules),
      version: task.version + 1,
    );
    _state.tasks[taskId] = updated;
    Task? nextTask;
    if (status == TaskStatus.completed && task.queueId != null) {
      final candidate = nextQueueTask(task, _state.tasks.values);
      if (candidate != null && !isTerminalTask(candidate)) {
        nextTask = candidate.copyWith(
          availableAt: nextLocalDayStart(now),
          updatedAt: now,
          version: candidate.version + 1,
        );
        _state.tasks[candidate.id] = nextTask;
      }
    }
    final response = _mutationResponse(
      state: _deliveryState,
      task: updated,
      operationId: operationId,
      nextTask: nextTask,
    );
    _state.operations[operationId] = response;
    _appendEvent(updated, 'upsert');
    if (nextTask != null) _appendEvent(nextTask, 'upsert');
    await _save();
    return response;
  }

  List<TaskSchedule> _parseSchedules(Object? raw) {
    if (raw is! List || raw.isEmpty) {
      throw const RouterServiceException(
        'invalid_schedule',
        'At least one schedule is required.',
      );
    }
    try {
      return raw
          .map((item) {
            if (item is! Map) {
              throw const FormatException('Schedule must be an object.');
            }
            final normalized = <String, Object?>{
              for (final entry in item.entries)
                entry.key.toString(): entry.value,
            };
            final rawId = normalized['id'];
            if (rawId == null || (rawId is String && rawId.trim().isEmpty)) {
              normalized['id'] = ids.createId('schedule');
            }
            return TaskSchedule.fromJson(normalized);
          })
          .toList(growable: false);
    } on RouterServiceException {
      rethrow;
    } on Object catch (error) {
      throw RouterServiceException('invalid_schedule', '$error');
    }
  }

  void _validateTaskForCreation(Task task) {
    final errors = validateTask(task);
    if (errors.isNotEmpty) {
      throw RouterServiceException('invalid_task', errors.join('; '));
    }
    if (task.queueId != null) {
      final duplicate = _state.tasks.values.any(
        (existing) =>
            existing.id != task.id &&
            existing.queueId == task.queueId &&
            existing.queuePosition == task.queuePosition,
      );
      if (duplicate) {
        throw const RouterServiceException(
          'queue_conflict',
          'A task with this queue position already exists.',
        );
      }
    }
    for (final schedule in task.schedules) {
      if (schedule.kind == ScheduleKind.once &&
          schedule.at != null &&
          !schedule.at!.isAfter(_now())) {
        throw const RouterServiceException(
          'invalid_schedule',
          'A one-shot schedule must be in the future.',
        );
      }
    }
  }

  Task _taskOrThrow(String taskId) {
    final task = _state.tasks[taskId];
    if (task == null) {
      throw const RouterServiceException('not_found', 'Task was not found.');
    }
    return task;
  }

  void _checkExpectedVersion(Task task, Object? rawVersion) {
    if (rawVersion == null) return;
    final expected = (rawVersion as num).toInt();
    if (expected != task.version) {
      throw RouterServiceException(
        'version_conflict',
        'Task version $expected is stale; current version is ${task.version}.',
      );
    }
  }

  DeviceRecord _authorizedDevice(String deviceId, String? token) {
    final device = _state.devices[deviceId];
    if (device == null || !device.active) {
      throw const RouterServiceException(
        'forbidden_device',
        'The device is not paired or has been revoked.',
      );
    }
    if (token != null && device.tokenHash != ids.hashToken(token)) {
      throw const RouterServiceException(
        'unauthorized',
        'The device token is invalid.',
      );
    }
    return device;
  }

  Map<String, Object?> _mutationResponse({
    required String state,
    required Task task,
    required String operationId,
    Task? nextTask,
  }) {
    return {
      'protocol_version': 1,
      'state': state,
      'operation_id': operationId,
      'task': task.toJson(),
      if (nextTask != null) 'next_task': nextTask.toJson(),
      'delivery': {
        'paired_devices': _activeDevices.length,
        'queued_devices': _activeDevices.length,
        'scheduled_devices': 0,
      },
    };
  }

  String get _deliveryState => _activeDevices.isEmpty ? 'accepted' : 'queued';

  List<DeviceRecord> get _activeDevices =>
      _state.devices.values.where((device) => device.active).toList();

  List<TaskSchedule> _disableSchedules(List<TaskSchedule> schedules) =>
      schedules
          .map((schedule) => schedule.copyWith(enabled: false))
          .toList(growable: false);

  void _appendEvent(Task task, String action) {
    _state.cursor += 1;
    final event = SyncEvent(
      cursor: _cursorValue(_state.cursor),
      entity: 'task',
      action: action,
      id: task.id,
      version: task.version,
      payload: task.toJson(),
      createdAt: _now(),
    );
    _state.events.add(event);
    if (_state.events.length > 5000) {
      _state.events = _state.events.sublist(_state.events.length - 5000);
    }
  }

  void _removeExpiredPairings() {
    _state.pairingRequests.removeWhere(
      (_, request) => request.expiredAt(_now()),
    );
  }

  Map<String, Object?> _publicDevice(DeviceRecord device) => {
    'id': device.id,
    'name': device.name,
    'created_at': device.createdAt.toUtc().toIso8601String(),
    'last_seen_at': device.lastSeenAt?.toUtc().toIso8601String(),
    'revoked_at': device.revokedAt?.toUtc().toIso8601String(),
    'active': device.active,
    'cursor': device.cursor,
  };

  Map<String, String> _parseMetadata(Object? raw) {
    if (raw is! Map) return const <String, String>{};
    return raw.map((key, value) => MapEntry(key.toString(), value.toString()));
  }

  String? _parseOptionalString(Object? raw, String key) {
    if (raw == null) return null;
    if (raw is! String) {
      throw RouterServiceException('invalid_task', '$key must be a string.');
    }
    final value = raw.trim();
    return value.isEmpty ? null : value;
  }

  int? _parseOptionalInt(Object? raw, String key) {
    if (raw == null) return null;
    if (raw is! num || raw.toInt().toDouble() != raw.toDouble()) {
      throw RouterServiceException('invalid_task', '$key must be an integer.');
    }
    return raw.toInt();
  }

  DateTime? _parseOptionalDateTime(Object? raw, String key) {
    if (raw == null) return null;
    if (raw is! String) {
      throw RouterServiceException('invalid_task', '$key must be an instant.');
    }
    try {
      return DateTime.parse(raw).toLocal();
    } on FormatException {
      throw RouterServiceException('invalid_task', '$key must be an instant.');
    }
  }

  String _requiredString(Map<String, Object?> values, String key) {
    final value = values[key];
    if (value is! String || value.trim().isEmpty) {
      throw RouterServiceException('invalid_request', '$key is required.');
    }
    return value;
  }

  Future<void> _ready() async {
    if (!_initialized) await initialize();
  }

  Future<void> _save() => store.write(_state);

  static String _cursorValue(int value) =>
      'cursor_${value.toString().padLeft(6, '0')}';

  static int _parseCursor(String value) {
    final match = RegExp(r'^cursor_(\d+)$').firstMatch(value);
    if (match == null) {
      throw const RouterServiceException(
        'sync_cursor_invalid',
        'The sync cursor has an invalid format.',
      );
    }
    return int.parse(match.group(1)!);
  }
}
