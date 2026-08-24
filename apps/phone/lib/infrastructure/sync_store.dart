import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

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
}
