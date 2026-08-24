import 'task.dart';

enum NotificationAction { open, complete, snooze }

class NotificationInteraction {
  const NotificationInteraction({required this.taskId, required this.action});

  final String taskId;
  final NotificationAction action;
}

abstract interface class NotificationScheduler {
  Stream<NotificationInteraction> get interactions;

  Future<bool> checkPermission();

  Future<bool> requestPermission();

  Future<String> deviceTimezone();

  Future<NotificationInteraction?> readInitialInteraction();

  Future<void> schedule(Task task, TaskSchedule schedule);

  Future<void> cancel(TaskSchedule schedule);

  Future<void> rescheduleAll(Iterable<Task> tasks);
}

class NotificationSchedulerException implements Exception {
  const NotificationSchedulerException(this.message);

  final String message;

  @override
  String toString() => message;
}
