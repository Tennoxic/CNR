import 'package:flutter/services.dart';

import '../domain/notification_scheduler.dart';
import '../domain/task.dart';

class AndroidNotificationScheduler implements NotificationScheduler {
  AndroidNotificationScheduler({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('dev.cnr.cnr_phone/notifications'),
       _eventChannel =
           eventChannel ??
           const EventChannel('dev.cnr.cnr_phone/notification_taps');

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  @override
  Stream<NotificationInteraction> get interactions {
    return _eventChannel.receiveBroadcastStream().map((event) {
      final payload = (event as Map<Object?, Object?>).map(
        (key, value) => MapEntry(key! as String, value),
      );
      return _interactionFromPayload(payload);
    });
  }

  @override
  Future<bool> checkPermission() async {
    try {
      return await _methodChannel.invokeMethod<bool>('checkPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      throw NotificationSchedulerException(
        error.message ?? 'Notification permission status could not be read.',
      );
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      return await _methodChannel.invokeMethod<bool>('requestPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException catch (error) {
      throw NotificationSchedulerException(
        error.message ?? 'Notification permission could not be requested.',
      );
    }
  }

  @override
  Future<String> deviceTimezone() async {
    try {
      return await _methodChannel.invokeMethod<String>('deviceTimezone') ??
          'UTC';
    } on MissingPluginException {
      return 'UTC';
    } on PlatformException catch (error) {
      throw NotificationSchedulerException(
        error.message ?? 'Device timezone could not be read.',
      );
    }
  }

  @override
  Future<NotificationInteraction?> readInitialInteraction() async {
    try {
      final payload = await _methodChannel.invokeMapMethod<String, Object?>(
        'getInitialInteraction',
      );
      return payload == null ? null : _interactionFromPayload(payload);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      throw NotificationSchedulerException(
        error.message ?? 'Notification interaction could not be read.',
      );
    }
  }

  @override
  Future<void> schedule(Task task, TaskSchedule schedule) async {
    final occurrence = nextOccurrence(schedule);
    if (occurrence == null) return;
    await _invokeVoid('schedule', <String, Object?>{
      'schedule_id': schedule.id,
      'task_id': task.id,
      'title': task.title,
      'body':
          schedule.messageOverride ??
          (task.body.isEmpty ? 'Reminder' : task.body),
      'kind': schedule.kind.value,
      'time_of_day': schedule.timeOfDay,
      'weekdays': schedule.weekdays,
      'timezone': schedule.timezone,
      'at_millis': occurrence.millisecondsSinceEpoch,
    });
  }

  @override
  Future<void> cancel(TaskSchedule schedule) async {
    await _invokeVoid('cancel', <String, Object?>{'schedule_id': schedule.id});
  }

  @override
  Future<void> rescheduleAll(Iterable<Task> tasks) async {
    final schedules = <Map<String, Object?>>[];
    final now = DateTime.now();
    for (final task in tasks) {
      if (task.status == TaskStatus.completed ||
          task.status == TaskStatus.cancelled ||
          task.status == TaskStatus.archived) {
        continue;
      }
      for (final schedule in task.schedules) {
        final occurrence = nextOccurrence(schedule, from: now);
        if (schedule.enabled && occurrence != null) {
          schedules.add({
            'schedule_id': schedule.id,
            'task_id': task.id,
            'title': task.title,
            'body':
                schedule.messageOverride ??
                (task.body.isEmpty ? 'Reminder' : task.body),
            'kind': schedule.kind.value,
            'time_of_day': schedule.timeOfDay,
            'weekdays': schedule.weekdays,
            'timezone': schedule.timezone,
            'at_millis': occurrence.millisecondsSinceEpoch,
          });
        }
      }
    }
    await _invokeVoid('rescheduleAll', <String, Object?>{
      'schedules': schedules,
    });
  }

  Future<void> _invokeVoid(String method, [Object? arguments]) async {
    try {
      await _methodChannel.invokeMethod<void>(method, arguments);
    } on PlatformException catch (error) {
      throw NotificationSchedulerException(
        error.message ?? 'The local notification could not be updated.',
      );
    } on MissingPluginException {
      throw const NotificationSchedulerException(
        'Local notifications are unavailable on this platform.',
      );
    }
  }

  NotificationInteraction _interactionFromPayload(
    Map<String, Object?> payload,
  ) {
    final action = switch (payload['action']) {
      'complete' => NotificationAction.complete,
      'snooze' => NotificationAction.snooze,
      _ => NotificationAction.open,
    };
    return NotificationInteraction(
      taskId: payload['task_id']! as String,
      action: action,
    );
  }
}
