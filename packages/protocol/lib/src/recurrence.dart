import 'models.dart';
import 'validation.dart';

DateTime? nextOccurrence(TaskSchedule schedule, {DateTime? from}) {
  if (!schedule.enabled) return null;
  final now = from ?? DateTime.now();
  switch (schedule.kind) {
    case ScheduleKind.once:
      final at = schedule.at;
      return at != null && at.isAfter(now) ? at : null;
    case ScheduleKind.daily:
      final time = parseTimeOfDay(schedule.timeOfDay!);
      var candidate = DateTime(
        now.year,
        now.month,
        now.day,
        time.hour,
        time.minute,
      );
      if (!candidate.isAfter(now)) {
        candidate = candidate.add(const Duration(days: 1));
      }
      return candidate;
    case ScheduleKind.weekly:
      final time = parseTimeOfDay(schedule.timeOfDay!);
      for (var offset = 0; offset < 7; offset++) {
        final date = now.add(Duration(days: offset));
        if (!schedule.weekdays.contains(date.weekday)) continue;
        final candidate = DateTime(
          date.year,
          date.month,
          date.day,
          time.hour,
          time.minute,
        );
        if (candidate.isAfter(now)) return candidate;
      }
      return DateTime(now.year, now.month, now.day + 7, time.hour, time.minute);
  }
}

DateTime? nextTaskOccurrence(Task task, {DateTime? from}) {
  DateTime? next;
  for (final schedule in task.schedules) {
    final occurrence = nextOccurrence(schedule, from: from);
    if (occurrence == null) continue;
    if (next == null || occurrence.isBefore(next)) next = occurrence;
  }
  return next;
}
