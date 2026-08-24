import 'dart:async';

import 'package:cnr_phone/domain/notification_scheduler.dart';
import 'package:cnr_phone/domain/task.dart';

class FakeNotificationScheduler implements NotificationScheduler {
  final controller = StreamController<NotificationInteraction>.broadcast();
  final scheduled = <TaskSchedule>[];
  final cancelled = <TaskSchedule>[];
  List<Task> rescheduledTasks = const [];

  @override
  Stream<NotificationInteraction> get interactions => controller.stream;

  @override
  Future<bool> checkPermission() async => true;

  @override
  Future<bool> requestPermission() async => true;

  @override
  Future<String> deviceTimezone() async => 'Europe/Istanbul';

  @override
  Future<NotificationInteraction?> readInitialInteraction() async => null;

  @override
  Future<void> schedule(Task task, TaskSchedule schedule) async {
    scheduled.add(schedule);
  }

  @override
  Future<void> cancel(TaskSchedule schedule) async {
    cancelled.add(schedule);
  }

  @override
  Future<void> rescheduleAll(Iterable<Task> tasks) async {
    rescheduledTasks = tasks.toList(growable: false);
  }

  Future<void> dispose() => controller.close();
}
