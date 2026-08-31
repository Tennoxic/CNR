import 'dart:convert';

enum TaskStatus { pending, inProgress, completed, snoozed, cancelled, archived }

extension TaskStatusSerialization on TaskStatus {
  String get value => switch (this) {
    TaskStatus.pending => 'pending',
    TaskStatus.inProgress => 'in_progress',
    TaskStatus.completed => 'completed',
    TaskStatus.snoozed => 'snoozed',
    TaskStatus.cancelled => 'cancelled',
    TaskStatus.archived => 'archived',
  };
}

TaskStatus taskStatusFromValue(String value) => switch (value) {
  'pending' => TaskStatus.pending,
  'in_progress' => TaskStatus.inProgress,
  'completed' => TaskStatus.completed,
  'snoozed' => TaskStatus.snoozed,
  'cancelled' => TaskStatus.cancelled,
  'archived' => TaskStatus.archived,
  _ => throw FormatException('Unknown task status: $value'),
};

enum TaskPriority { low, normal, high, urgent }

extension TaskPrioritySerialization on TaskPriority {
  String get value => name;
}

TaskPriority taskPriorityFromValue(String? value) => switch (value) {
  'low' => TaskPriority.low,
  'high' => TaskPriority.high,
  'urgent' => TaskPriority.urgent,
  _ => TaskPriority.normal,
};

enum TaskSource { codex, phone, desktop, import }

extension TaskSourceSerialization on TaskSource {
  String get value => name;
}

TaskSource taskSourceFromValue(String? value) => switch (value) {
  'phone' => TaskSource.phone,
  'desktop' => TaskSource.desktop,
  'import' => TaskSource.import,
  _ => TaskSource.codex,
};

enum ScheduleKind { once, daily, weekly }

extension ScheduleKindSerialization on ScheduleKind {
  String get value => name;
}

ScheduleKind scheduleKindFromValue(String? value) => switch (value) {
  'daily' => ScheduleKind.daily,
  'weekly' => ScheduleKind.weekly,
  _ => ScheduleKind.once,
};

class TaskSchedule {
  const TaskSchedule({
    required this.id,
    required this.timezone,
    this.kind = ScheduleKind.once,
    this.at,
    this.timeOfDay,
    this.weekdays = const <int>[],
    this.messageOverride,
    this.enabled = true,
    this.version = 1,
  });

  final String id;
  final ScheduleKind kind;
  final DateTime? at;
  final String? timeOfDay;
  final List<int> weekdays;
  final String timezone;
  final String? messageOverride;
  final bool enabled;
  final int version;

  TaskSchedule copyWith({
    String? id,
    ScheduleKind? kind,
    DateTime? at,
    bool clearAt = false,
    String? timeOfDay,
    bool clearTimeOfDay = false,
    List<int>? weekdays,
    String? timezone,
    String? messageOverride,
    bool clearMessageOverride = false,
    bool? enabled,
    int? version,
  }) {
    return TaskSchedule(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      at: clearAt ? null : at ?? this.at,
      timeOfDay: clearTimeOfDay ? null : timeOfDay ?? this.timeOfDay,
      weekdays: weekdays ?? this.weekdays,
      timezone: timezone ?? this.timezone,
      messageOverride: clearMessageOverride
          ? null
          : messageOverride ?? this.messageOverride,
      enabled: enabled ?? this.enabled,
      version: version ?? this.version,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.value,
    if (at != null) 'at': at!.toIso8601String(),
    if (timeOfDay != null) 'time_of_day': timeOfDay,
    if (weekdays.isNotEmpty) 'weekdays': weekdays,
    'timezone': timezone,
    'message_override': messageOverride,
    'enabled': enabled,
    'version': version,
  };

  factory TaskSchedule.fromJson(Map<String, Object?> json) {
    final rawWeekdays = json['weekdays'];
    return TaskSchedule(
      id: _requiredString(json, 'id'),
      kind: scheduleKindFromValue(json['kind'] as String?),
      at: json['at'] == null
          ? null
          : DateTime.parse(json['at']! as String).toLocal(),
      timeOfDay: json['time_of_day'] as String?,
      weekdays: rawWeekdays is List
          ? rawWeekdays.map((item) => (item as num).toInt()).toList()
          : const <int>[],
      timezone: _requiredString(json, 'timezone'),
      messageOverride: json['message_override'] as String?,
      enabled: (json['enabled'] as bool?) ?? true,
      version: (json['version'] as num?)?.toInt() ?? 1,
    );
  }
}

class Task {
  const Task({
    required this.id,
    required this.title,
    required this.body,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.schedules,
    this.priority = TaskPriority.normal,
    this.source = TaskSource.codex,
    this.metadata = const <String, String>{},
    this.queueId,
    this.queuePosition,
    this.availableAt,
    this.completedAt,
    this.version = 1,
  });

  final String id;
  final String title;
  final String body;
  final TaskStatus status;
  final TaskPriority priority;
  final TaskSource source;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? completedAt;
  final List<TaskSchedule> schedules;
  final Map<String, String> metadata;
  final String? queueId;
  final int? queuePosition;
  final DateTime? availableAt;
  final int version;

  Task copyWith({
    String? title,
    String? body,
    TaskStatus? status,
    TaskPriority? priority,
    TaskSource? source,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? completedAt,
    bool clearCompletedAt = false,
    List<TaskSchedule>? schedules,
    Map<String, String>? metadata,
    String? queueId,
    int? queuePosition,
    DateTime? availableAt,
    bool clearAvailableAt = false,
    int? version,
  }) {
    return Task(
      id: id,
      title: title ?? this.title,
      body: body ?? this.body,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      source: source ?? this.source,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      completedAt: clearCompletedAt ? null : completedAt ?? this.completedAt,
      schedules: schedules ?? this.schedules,
      metadata: metadata ?? this.metadata,
      queueId: queueId ?? this.queueId,
      queuePosition: queuePosition ?? this.queuePosition,
      availableAt: clearAvailableAt ? null : availableAt ?? this.availableAt,
      version: version ?? this.version,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'status': status.value,
    'priority': priority.value,
    'source': source.value,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'completed_at': completedAt?.toUtc().toIso8601String(),
    'metadata': metadata,
    if (queueId != null) 'queue_id': queueId,
    if (queuePosition != null) 'queue_position': queuePosition,
    if (availableAt != null)
      'available_at': availableAt!.toUtc().toIso8601String(),
    'schedules': schedules.map((schedule) => schedule.toJson()).toList(),
    'version': version,
  };

  String encode() => jsonEncode(toJson());

  factory Task.fromJson(Map<String, Object?> json) {
    final rawSchedules = json['schedules'];
    if (rawSchedules is! List) {
      throw const FormatException('Task schedules must be a list.');
    }
    final rawMetadata = json['metadata'];
    final rawQueueId = (json['queue_id'] as String?)?.trim();
    return Task(
      id: _requiredString(json, 'id'),
      title: _requiredString(json, 'title'),
      body: (json['body'] as String?) ?? '',
      status: taskStatusFromValue(_requiredString(json, 'status')),
      priority: taskPriorityFromValue(json['priority'] as String?),
      source: taskSourceFromValue(json['source'] as String?),
      createdAt: DateTime.parse(_requiredString(json, 'created_at')).toLocal(),
      updatedAt: DateTime.parse(_requiredString(json, 'updated_at')).toLocal(),
      completedAt: json['completed_at'] == null
          ? null
          : DateTime.parse(json['completed_at']! as String).toLocal(),
      metadata: rawMetadata is Map
          ? rawMetadata.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const <String, String>{},
      queueId: rawQueueId == null || rawQueueId.isEmpty ? null : rawQueueId,
      queuePosition: (json['queue_position'] as num?)?.toInt(),
      availableAt: json['available_at'] == null
          ? null
          : DateTime.parse(json['available_at']! as String).toLocal(),
      schedules: rawSchedules
          .map(
            (item) => TaskSchedule.fromJson(
              (item as Map).map(
                (key, value) => MapEntry(key.toString(), value),
              ),
            ),
          )
          .toList(growable: false),
      version: (json['version'] as num?)?.toInt() ?? 1,
    );
  }
}

class DeviceRecord {
  const DeviceRecord({
    required this.id,
    required this.name,
    required this.tokenHash,
    required this.createdAt,
    required this.lastSeenAt,
    this.revokedAt,
    this.cursor = 'cursor_000000',
  });

  final String id;
  final String name;
  final String tokenHash;
  final DateTime createdAt;
  final DateTime? lastSeenAt;
  final DateTime? revokedAt;
  final String cursor;

  bool get active => revokedAt == null;

  DeviceRecord copyWith({
    String? name,
    String? tokenHash,
    DateTime? lastSeenAt,
    String? cursor,
    DateTime? revokedAt,
    bool clearRevokedAt = false,
  }) {
    return DeviceRecord(
      id: id,
      name: name ?? this.name,
      tokenHash: tokenHash ?? this.tokenHash,
      createdAt: createdAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      revokedAt: clearRevokedAt ? null : revokedAt ?? this.revokedAt,
      cursor: cursor ?? this.cursor,
    );
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'token_hash': tokenHash,
    'created_at': createdAt.toUtc().toIso8601String(),
    'last_seen_at': lastSeenAt?.toUtc().toIso8601String(),
    'revoked_at': revokedAt?.toUtc().toIso8601String(),
    'cursor': cursor,
  };

  factory DeviceRecord.fromJson(Map<String, Object?> json) => DeviceRecord(
    id: _requiredString(json, 'id'),
    name: _requiredString(json, 'name'),
    tokenHash: _requiredString(json, 'token_hash'),
    createdAt: DateTime.parse(_requiredString(json, 'created_at')).toLocal(),
    lastSeenAt: json['last_seen_at'] == null
        ? null
        : DateTime.parse(json['last_seen_at']! as String).toLocal(),
    revokedAt: json['revoked_at'] == null
        ? null
        : DateTime.parse(json['revoked_at']! as String).toLocal(),
    cursor: (json['cursor'] as String?) ?? 'cursor_000000',
  );
}

String _requiredString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is! String || value.isEmpty) {
    throw FormatException('Missing or invalid $key.');
  }
  return value;
}
