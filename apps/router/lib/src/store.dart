import 'dart:convert';
import 'dart:io';

import 'package:cnr_protocol/cnr_protocol.dart';
import 'package:path/path.dart' as path;

class SyncEvent {
  const SyncEvent({
    required this.cursor,
    required this.entity,
    required this.action,
    required this.id,
    required this.version,
    required this.payload,
    required this.createdAt,
  });

  final String cursor;
  final String entity;
  final String action;
  final String id;
  final int version;
  final Map<String, Object?> payload;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'cursor': cursor,
    'entity': entity,
    'action': action,
    'id': id,
    'version': version,
    'payload': payload,
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  factory SyncEvent.fromJson(Map<String, Object?> json) => SyncEvent(
    cursor: json['cursor']! as String,
    entity: json['entity']! as String,
    action: json['action']! as String,
    id: json['id']! as String,
    version: (json['version']! as num).toInt(),
    payload: (json['payload']! as Map).map(
      (key, value) => MapEntry(key.toString(), value),
    ),
    createdAt: DateTime.parse(json['created_at']! as String).toLocal(),
  );
}

class PairingRequest {
  const PairingRequest({required this.code, required this.expiresAt});

  final String code;
  final DateTime expiresAt;

  bool get expired => expiredAt(DateTime.now());

  bool expiredAt(DateTime now) => !expiresAt.isAfter(now);

  Map<String, Object?> toJson() => {
    'code': code,
    'expires_at': expiresAt.toUtc().toIso8601String(),
  };

  factory PairingRequest.fromJson(Map<String, Object?> json) => PairingRequest(
    code: json['code']! as String,
    expiresAt: DateTime.parse(json['expires_at']! as String).toLocal(),
  );
}

class RouterState {
  RouterState({
    required this.routerId,
    required this.cursor,
    required this.tasks,
    required this.devices,
    required this.pairingRequests,
    required this.operations,
    required this.events,
  });

  factory RouterState.empty(String routerId) => RouterState(
    routerId: routerId,
    cursor: 0,
    tasks: <String, Task>{},
    devices: <String, DeviceRecord>{},
    pairingRequests: <String, PairingRequest>{},
    operations: <String, Map<String, Object?>>{},
    events: <SyncEvent>[],
  );

  String routerId;
  int cursor;
  Map<String, Task> tasks;
  Map<String, DeviceRecord> devices;
  Map<String, PairingRequest> pairingRequests;
  Map<String, Map<String, Object?>> operations;
  List<SyncEvent> events;

  Map<String, Object?> toJson() => {
    'schema_version': 4,
    'router_id': routerId,
    'cursor': cursor,
    'tasks': tasks.values.map((task) => task.toJson()).toList(),
    'devices': devices.values.map((device) => device.toJson()).toList(),
    'pairing_requests': pairingRequests.values
        .map((request) => request.toJson())
        .toList(),
    'operations': operations,
    'events': events.map((event) => event.toJson()).toList(),
  };

  factory RouterState.fromJson(Map<String, Object?> json) {
    final rawTasks = json['tasks'];
    final rawDevices = json['devices'];
    final rawPairings = json['pairing_requests'];
    final rawOperations = json['operations'];
    final rawEvents = json['events'];
    if (rawTasks is! List ||
        rawDevices is! List ||
        rawPairings is! List ||
        rawEvents is! List) {
      throw const FormatException('Router state has an invalid shape.');
    }
    return RouterState(
      routerId: json['router_id']! as String,
      cursor: (json['cursor'] as num?)?.toInt() ?? 0,
      tasks: {
        for (final item in rawTasks)
          (item as Map)['id'] as String: Task.fromJson(
            item.map((key, value) => MapEntry(key.toString(), value)),
          ),
      },
      devices: {
        for (final item in rawDevices)
          (item as Map)['id'] as String: DeviceRecord.fromJson(
            item.map((key, value) => MapEntry(key.toString(), value)),
          ),
      },
      pairingRequests: {
        for (final item in rawPairings)
          (item as Map)['code'] as String: PairingRequest.fromJson(
            item.map((key, value) => MapEntry(key.toString(), value)),
          ),
      },
      operations: rawOperations is Map
          ? rawOperations.map(
              (key, value) => MapEntry(
                key.toString(),
                (value as Map).map(
                  (innerKey, innerValue) =>
                      MapEntry(innerKey.toString(), innerValue),
                ),
              ),
            )
          : <String, Map<String, Object?>>{},
      events: rawEvents
          .map(
            (item) => SyncEvent.fromJson(
              (item as Map).map(
                (key, value) => MapEntry(key.toString(), value),
              ),
            ),
          )
          .toList(growable: true),
    );
  }
}

class RouterStore {
  RouterStore(this.file);

  final File file;

  static Future<RouterStore> open(String? filePath) async {
    final resolved = filePath == null || filePath.isEmpty
        ? path.join(Directory.current.path, '.cnr', 'router.json')
        : filePath;
    final store = RouterStore(File(resolved));
    await store.file.parent.create(recursive: true);
    return store;
  }

  Future<RouterState?> read() async {
    if (!await file.exists()) return null;
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map)
        throw const FormatException('State is not an object.');
      return RouterState.fromJson(
        decoded.map((key, value) => MapEntry(key.toString(), value)),
      );
    } on FormatException {
      rethrow;
    } on Object catch (error) {
      throw FormatException('Router state could not be read: $error');
    }
  }

  Future<void> write(RouterState state) async {
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      const JsonEncoder.withIndent('  ').convert(state.toJson()),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}
