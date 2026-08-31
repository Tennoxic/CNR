import 'models.dart';

class ProtocolValidationException implements Exception {
  const ProtocolValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}

List<String> validateSchedule(TaskSchedule schedule) {
  final errors = <String>[];
  if (schedule.id.trim().isEmpty) errors.add('schedule id is required');
  if (schedule.timezone.trim().isEmpty) errors.add('timezone is required');
  switch (schedule.kind) {
    case ScheduleKind.once:
      if (schedule.at == null) errors.add('once schedule requires at');
      if (schedule.timeOfDay != null) {
        errors.add('once schedule must not contain time_of_day');
      }
      if (schedule.weekdays.isNotEmpty) {
        errors.add('once schedule must not contain weekdays');
      }
    case ScheduleKind.daily:
      if (!isValidTimeOfDay(schedule.timeOfDay)) {
        errors.add('daily schedule requires time_of_day in HH:mm format');
      }
      if (schedule.at != null) errors.add('daily schedule must not contain at');
      if (schedule.weekdays.isNotEmpty) {
        errors.add('daily schedule must not contain weekdays');
      }
    case ScheduleKind.weekly:
      if (!isValidTimeOfDay(schedule.timeOfDay)) {
        errors.add('weekly schedule requires time_of_day in HH:mm format');
      }
      if (schedule.at != null) {
        errors.add('weekly schedule must not contain at');
      }
      if (schedule.weekdays.isEmpty) {
        errors.add('weekly schedule requires at least one weekday');
      }
      if (schedule.weekdays.any((day) => day < 1 || day > 7)) {
        errors.add('weekday must be between 1 and 7');
      }
  }
  return errors;
}

List<String> validateTask(Task task) {
  final errors = <String>[];
  if (task.id.trim().isEmpty) errors.add('task id is required');
  if (task.title.trim().isEmpty) errors.add('task title is required');
  if (task.version < 1) errors.add('task version must be positive');
  if (task.schedules.isEmpty) errors.add('at least one schedule is required');
  final hasQueueId = task.queueId != null && task.queueId!.trim().isNotEmpty;
  if (hasQueueId != (task.queuePosition != null)) {
    errors.add('queue_id and queue_position must be provided together');
  }
  if (task.queuePosition != null && task.queuePosition! < 1) {
    errors.add('queue_position must be positive');
  }
  if (!hasQueueId && task.availableAt != null) {
    errors.add('available_at requires a queue task');
  }
  for (final schedule in task.schedules) {
    errors.addAll(validateSchedule(schedule));
  }
  return errors;
}

void ensureValidTask(Task task) {
  final errors = validateTask(task);
  if (errors.isNotEmpty) {
    throw ProtocolValidationException(errors.join('; '));
  }
}

bool isValidTimeOfDay(String? value) {
  if (value == null) return false;
  final match = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(value);
  if (match == null) return false;
  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  return hour >= 0 && hour <= 23 && minute >= 0 && minute <= 59;
}

({int hour, int minute}) parseTimeOfDay(String value) {
  if (!isValidTimeOfDay(value)) {
    throw ProtocolValidationException('Invalid time_of_day: $value');
  }
  final pieces = value.split(':');
  return (hour: int.parse(pieces[0]), minute: int.parse(pieces[1]));
}
