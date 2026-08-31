import 'package:flutter/material.dart';

import '../application/task_service.dart';
import '../domain/task.dart';
import 'task_form_page.dart';

class TaskDetailPage extends StatefulWidget {
  const TaskDetailPage({
    required this.service,
    required this.task,
    this.locked = false,
    this.onCompleted,
    super.key,
  });

  final TaskService service;
  final Task task;
  final bool locked;
  final Future<void> Function(Task task)? onCompleted;

  @override
  State<TaskDetailPage> createState() => _TaskDetailPageState();
}

class _TaskDetailPageState extends State<TaskDetailPage> {
  late Task _task = widget.task;
  bool _busy = false;

  Future<void> _complete() async {
    await _runAction(() async {
      final original = _task;
      final completed = await widget.service.completeTask(original);
      await widget.onCompleted?.call(original);
      return completed;
    });
  }

  Future<void> _snooze() async {
    await _runAction(() => widget.service.snoozeTask(_task));
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel task?'),
        content: const Text('Future reminders for this task will be disabled.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancel task'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _runAction(() => widget.service.cancelTask(_task));
    }
  }

  Future<void> _edit() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            TaskFormPage(service: widget.service, initialTask: _task),
      ),
    );
    if (changed == true && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _runAction(Future<Task> Function() action) async {
    setState(() => _busy = true);
    try {
      _task = await action();
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final nextReminder = widget.locked ? null : nextTaskOccurrence(_task);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Task details'),
        actions: [
          if (!widget.locked &&
              _task.status != TaskStatus.completed &&
              _task.status != TaskStatus.cancelled)
            IconButton(
              tooltip: 'Edit task',
              onPressed: _busy ? null : _edit,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
        children: [
          Text(_task.title, style: Theme.of(context).textTheme.headlineSmall),
          if (_task.body.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(_task.body, style: Theme.of(context).textTheme.bodyLarge),
          ],
          const SizedBox(height: 24),
          Card.outlined(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.info_outline),
                  title: const Text('Status'),
                  subtitle: Text(
                    widget.locked
                        ? 'Locked until the previous task is complete'
                        : _statusLabel(_task.status),
                  ),
                ),
                if (nextReminder != null) ...[
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.notifications_outlined),
                    title: const Text('Reminder'),
                    subtitle: Text(
                      '${localizations.formatMediumDate(nextReminder)} · '
                      '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(nextReminder))}',
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 28),
          if (!widget.locked &&
              _task.status != TaskStatus.completed &&
              _task.status != TaskStatus.cancelled) ...[
            FilledButton.icon(
              onPressed: _busy ? null : _complete,
              icon: const Icon(Icons.check),
              label: const Text('Complete task'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _busy ? null : _snooze,
              icon: const Icon(Icons.snooze_outlined),
              label: const Text('Snooze for 10 minutes'),
            ),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: _busy ? null : _cancel,
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('Cancel task'),
            ),
          ],
        ],
      ),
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
