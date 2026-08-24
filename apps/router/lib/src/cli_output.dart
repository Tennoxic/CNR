import 'router_service.dart';

/// Builds stable terminal output for the bounded CNR CLI.
class CliOutput {
  const CliOutput._();

  static Map<String, Object?> success({
    required Map<String, Object?> response,
    required String action,
  }) {
    final task = _asMap(response['task']);
    if (task == null || task['id'] is! String) {
      throw const RouterServiceException(
        'internal_error',
        'The task mutation response did not contain a task id.',
        retryable: false,
      );
    }

    final result = <String, Object?>{
      'status': 'success',
      'success': true,
      'action': action,
      'task_id': task['id'],
      'confirmation': _confirmation(action, task),
    };
    for (final entry in response.entries) {
      if (!result.containsKey(entry.key)) result[entry.key] = entry.value;
    }
    return result;
  }

  static String _confirmation(String action, Map<String, Object?> task) {
    final title = (task['title'] as String?)?.trim();
    final displayTitle = title == null || title.isEmpty
        ? task['id']! as String
        : title;
    final schedule = _scheduleSummary(task['schedules']);

    final sentence = switch (action) {
      'created' => 'was added',
      'updated' => 'was updated',
      'completed' => 'was completed',
      'cancelled' => 'was cancelled',
      'snoozed' => 'was snoozed',
      _ => 'was changed',
    };
    final suffix = action == 'snoozed' && schedule != null
        ? ' until $schedule'
        : action == 'created' && schedule != null
        ? ' for $schedule'
        : action == 'updated' && schedule != null
        ? ' for $schedule'
        : '';
    return 'Task "$displayTitle" $sentence$suffix.';
  }

  static String? _scheduleSummary(Object? rawSchedules) {
    if (rawSchedules is! List) return null;
    final summaries = <String>[];
    for (final rawSchedule in rawSchedules) {
      final schedule = _asMap(rawSchedule);
      if (schedule == null) continue;
      final timezone = schedule['timezone'];
      final timezoneSuffix = timezone is String && timezone.isNotEmpty
          ? ' ($timezone)'
          : '';
      switch (schedule['kind']) {
        case 'once':
          final at = schedule['at'];
          if (at is String && at.isNotEmpty) {
            summaries.add('$at$timezoneSuffix');
          }
        case 'daily':
          final time = schedule['time_of_day'];
          if (time is String && time.isNotEmpty) {
            summaries.add('daily at $time$timezoneSuffix');
          }
        case 'weekly':
          final time = schedule['time_of_day'];
          final weekdays = schedule['weekdays'];
          if (time is String && time.isNotEmpty && weekdays is List) {
            final days = weekdays.map((day) => '$day').join(',');
            summaries.add('weekly on [$days] at $time$timezoneSuffix');
          }
      }
    }
    return summaries.isEmpty ? null : summaries.join('; ');
  }

  static Map<String, Object?>? _asMap(Object? value) {
    if (value is! Map) return null;
    return value.map((key, value) => MapEntry(key.toString(), value));
  }
}
