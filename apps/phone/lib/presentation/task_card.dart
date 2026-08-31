import 'package:flutter/material.dart';

import '../domain/task.dart';

class TaskCard extends StatelessWidget {
  const TaskCard({
    required this.task,
    required this.onTap,
    required this.onComplete,
    required this.onSnooze,
    required this.onDelete,
    this.locked = false,
    super.key,
  });

  final Task task;
  final VoidCallback onTap;
  final VoidCallback? onComplete;
  final VoidCallback? onSnooze;
  final VoidCallback? onDelete;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      task.title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  _StatusChip(status: task.status, locked: locked),
                ],
              ),
              if (task.body.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(task.body, maxLines: 2, overflow: TextOverflow.ellipsis),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  const Icon(Icons.schedule_outlined, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text(_formatReminder(context))),
                ],
              ),
              if (task.schedules.any((schedule) => schedule.enabled)) ...[
                const SizedBox(height: 12),
                Text(
                  'Scheduled reminders',
                  style: Theme.of(context).textTheme.labelLarge,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: task.schedules
                      .where((schedule) => schedule.enabled)
                      .map(
                        (schedule) => Chip(
                          avatar: const Icon(
                            Icons.notifications_none,
                            size: 16,
                          ),
                          label: Text(_formatSchedule(context, schedule)),
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          visualDensity: VisualDensity.compact,
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
              const SizedBox(height: 8),
              if (locked)
                Text(
                  'Locked until the previous queue task is completed.',
                  style: Theme.of(context).textTheme.bodySmall,
                )
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton.icon(
                      onPressed: onSnooze,
                      icon: const Icon(Icons.snooze_outlined),
                      label: const Text('Snooze'),
                    ),
                    const SizedBox(width: 4),
                    FilledButton.tonalIcon(
                      onPressed: onComplete,
                      icon: const Icon(Icons.check),
                      label: const Text('Complete'),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      onPressed: onDelete,
                      tooltip: 'Delete task',
                      icon: const Icon(Icons.delete_outline),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatReminder(BuildContext context) {
    final at = nextTaskOccurrence(task);
    if (at == null) return 'No active reminder';
    final localizations = MaterialLocalizations.of(context);
    return '${localizations.formatMediumDate(at)} · '
        '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
  }

  String _formatSchedule(BuildContext context, TaskSchedule schedule) {
    final localizations = MaterialLocalizations.of(context);
    switch (schedule.kind) {
      case ScheduleKind.once:
        final at = schedule.at;
        if (at == null) return 'One-time';
        return '${localizations.formatMediumDate(at)} · '
            '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(at))}';
      case ScheduleKind.daily:
        return 'Daily · ${_formatClock(schedule.timeOfDay)}';
      case ScheduleKind.weekly:
        final weekdays = schedule.weekdays.map(_weekdayLabel).join(', ');
        final prefix = weekdays.isEmpty ? 'Weekly' : weekdays;
        return '$prefix · ${_formatClock(schedule.timeOfDay)}';
    }
  }

  String _formatClock(String? rawTime) {
    final parts = rawTime?.split(':');
    if (parts == null || parts.length != 2) return rawTime ?? 'Time not set';
    final hour = int.tryParse(parts[0]);
    final minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return rawTime!;
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  String _weekdayLabel(int weekday) => switch (weekday) {
    1 => 'Mon',
    2 => 'Tue',
    3 => 'Wed',
    4 => 'Thu',
    5 => 'Fri',
    6 => 'Sat',
    7 => 'Sun',
    _ => 'Day $weekday',
  };
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.status, required this.locked});

  final TaskStatus status;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    return Chip(
      label: Text(locked ? 'Locked' : _statusLabel(status)),
      visualDensity: VisualDensity.compact,
    );
  }

  String _statusLabel(TaskStatus status) => switch (status) {
    TaskStatus.pending => 'Pending',
    TaskStatus.inProgress => 'In progress',
    TaskStatus.completed => 'Completed',
    TaskStatus.snoozed => 'Snoozed',
    TaskStatus.cancelled => 'Cancelled',
    TaskStatus.archived => 'Archived',
  };
}
