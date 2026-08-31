import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

class PendingTaskCompletion {
  const PendingTaskCompletion({
    required this.taskId,
    required this.operationId,
    required this.expectedVersion,
  });

  final String taskId;
  final String operationId;
  final int expectedVersion;

  Map<String, Object?> toJson() => {
    'task_id': taskId,
    'operation_id': operationId,
    'expected_version': expectedVersion,
  };

  @override
  bool operator ==(Object other) =>
      other is PendingTaskCompletion &&
      other.taskId == taskId &&
      other.operationId == operationId &&
      other.expectedVersion == expectedVersion;

  @override
  int get hashCode => Object.hash(taskId, operationId, expectedVersion);

  factory PendingTaskCompletion.fromJson(Map<String, Object?> json) {
    final taskId = json['task_id'];
    final operationId = json['operation_id'];
    final expectedVersion = json['expected_version'];
    if (taskId is! String ||
        taskId.isEmpty ||
        operationId is! String ||
        operationId.isEmpty ||
        expectedVersion is! num) {
      throw const FormatException('Invalid pending task completion.');
    }
    return PendingTaskCompletion(
      taskId: taskId,
      operationId: operationId,
      expectedVersion: expectedVersion.toInt(),
    );
  }
}

class RouterConnection {
  const RouterConnection({
    required this.routerUrl,
    required this.routerId,
    required this.deviceId,
    required this.deviceToken,
    required this.name,
  });

  final String routerUrl;
  final String routerId;
  final String deviceId;
  final String deviceToken;
  final String name;

  Map<String, Object?> toJson() => {
    'router_url': routerUrl,
    'router_id': routerId,
    'device_id': deviceId,
    'device_token': deviceToken,
    'name': name,
  };

  factory RouterConnection.fromJson(Map<String, Object?> json) =>
      RouterConnection(
        routerUrl: json['router_url']! as String,
        routerId: json['router_id']! as String,
        deviceId: json['device_id']! as String,
        deviceToken: json['device_token']! as String,
        name: json['name']! as String,
      );
}

class SyncStore {
  SyncStore(this._preferences);

  static const connectionKey = 'cnr.router.connection.v3';
  static const deviceIdKey = 'cnr.router.device_id.v1';
  static const cursorKey = 'cnr.router.cursor.v1';
  static const completionOutboxKey = 'cnr.router.completion_outbox.v1';

  final SharedPreferences _preferences;

  String loadOrCreateDeviceId() {
    final existing = _preferences.getString(deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final id =
        'phone_${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}';
    _preferences.setString(deviceIdKey, id);
    return id;
  }

  RouterConnection? loadConnection() {
    final raw = _preferences.getString(connectionKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return RouterConnection.fromJson(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
    } on Object {
      return null;
    }
  }

  Future<void> saveConnection(RouterConnection connection) async {
    await _preferences.setString(
      connectionKey,
      jsonEncode(connection.toJson()),
    );
  }

  Future<void> clearConnection() async {
    await _preferences.remove(connectionKey);
    await _preferences.remove('cnr.router.connection.v2');
    await _preferences.remove('cnr.router.connection.v1');
    await _preferences.remove(cursorKey);
  }

  String loadCursor() => _preferences.getString(cursorKey) ?? 'cursor_000000';

  Future<void> saveCursor(String cursor) async {
    await _preferences.setString(cursorKey, cursor);
  }

  List<PendingTaskCompletion> loadPendingCompletions() {
    final raw = _preferences.getString(completionOutboxKey);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (item) => PendingTaskCompletion.fromJson(
              item.map((key, value) => MapEntry(key.toString(), value)),
            ),
          )
          .toList(growable: false);
    } on Object {
      return const [];
    }
  }

  bool hasPendingCompletion(String operationId) =>
      loadPendingCompletions().any((item) => item.operationId == operationId);

  Future<void> enqueueCompletion(PendingTaskCompletion completion) async {
    final pending = loadPendingCompletions();
    if (pending.any((item) => item.operationId == completion.operationId)) {
      return;
    }
    await _savePendingCompletions([...pending, completion]);
  }

  Future<void> removeCompletion(String operationId) async {
    final next = loadPendingCompletions()
        .where((item) => item.operationId != operationId)
        .toList(growable: false);
    await _savePendingCompletions(next);
  }

  Future<void> _savePendingCompletions(
    List<PendingTaskCompletion> completions,
  ) async {
    final saved = await _preferences.setString(
      completionOutboxKey,
      jsonEncode(completions.map((item) => item.toJson()).toList()),
    );
    if (!saved) {
      throw const SyncStoreException(
        'Pending task completion could not be saved locally.',
      );
    }
  }
}

class SyncStoreException implements Exception {
  const SyncStoreException(this.message);

  final String message;

  @override
  String toString() => message;
}
