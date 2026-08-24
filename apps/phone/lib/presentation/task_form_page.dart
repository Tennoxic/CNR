import 'package:flutter/material.dart';

import '../application/task_service.dart';
import '../domain/task.dart';

class TaskFormPage extends StatefulWidget {
  const TaskFormPage({required this.service, this.initialTask, super.key});

  final TaskService service;
  final Task? initialTask;

  @override
  State<TaskFormPage> createState() => _TaskFormPageState();
}

class _TaskFormPageState extends State<TaskFormPage> {
  static const weekdayLabels = <int, String>{
    1: 'Mon',
    2: 'Tue',
    3: 'Wed',
    4: 'Thu',
    5: 'Fri',
    6: 'Sat',
    7: 'Sun',
  };

  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  final Set<int> _weekdays = {1, 3};
  late DateTime _reminderAt;
  late TimeOfDay _recurringTime;
  ScheduleKind _kind = ScheduleKind.once;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _reminderAt = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
    ).add(const Duration(minutes: 2));
    _recurringTime = TimeOfDay.fromDateTime(_reminderAt);
    final initialTask = widget.initialTask;
    if (initialTask != null) {
      _titleController.text = initialTask.title;
      _bodyController.text = initialTask.body;
      final schedule = initialTask.schedules
          .where((item) => item.enabled)
          .firstOrNull;
      if (schedule != null) {
        _kind = schedule.kind;
        if (schedule.at != null) _reminderAt = schedule.at!;
        final time = schedule.timeOfDay?.split(':');
        if (time != null && time.length == 2) {
          _recurringTime = TimeOfDay(
            hour: int.tryParse(time[0]) ?? _recurringTime.hour,
            minute: int.tryParse(time[1]) ?? _recurringTime.minute,
          );
        }
        _weekdays
          ..clear()
          ..addAll(schedule.weekdays);
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  Future<void> _chooseDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _reminderAt,
      firstDate: DateTime.now(),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _reminderAt = DateTime(
        selected.year,
        selected.month,
        selected.day,
        _reminderAt.hour,
        _reminderAt.minute,
      );
    });
  }

  Future<void> _chooseOnceTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_reminderAt),
    );
    if (selected == null || !mounted) return;
    setState(() {
      _reminderAt = DateTime(
        _reminderAt.year,
        _reminderAt.month,
        _reminderAt.day,
        selected.hour,
        selected.minute,
      );
    });
  }

  Future<void> _chooseRecurringTime() async {
    final selected = await showTimePicker(
      context: context,
      initialTime: _recurringTime,
    );
    if (selected == null || !mounted) return;
    setState(() => _recurringTime = selected);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final schedule = switch (_kind) {
        ScheduleKind.once => TaskSchedule(
          id: widget.initialTask?.schedules.firstOrNull?.id ?? '',
          kind: ScheduleKind.once,
          at: _reminderAt,
          timezone: 'local',
        ),
        ScheduleKind.daily => TaskSchedule(
          id: widget.initialTask?.schedules.firstOrNull?.id ?? '',
          kind: ScheduleKind.daily,
          timeOfDay: _formatTime(_recurringTime),
          timezone: 'local',
        ),
        ScheduleKind.weekly => TaskSchedule(
          id: widget.initialTask?.schedules.firstOrNull?.id ?? '',
          kind: ScheduleKind.weekly,
          timeOfDay: _formatTime(_recurringTime),
          weekdays: _weekdays.toList()..sort(),
          timezone: 'local',
        ),
      };
      if (widget.initialTask == null) {
        await widget.service.createTask(
          title: _titleController.text,
          body: _bodyController.text,
          schedules: [schedule],
        );
      } else {
        await widget.service.updateTask(
          widget.initialTask!,
          title: _titleController.text,
          body: _bodyController.text,
          schedules: [schedule],
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      final message = error is TaskValidationException
          ? error.message
          : error.toString();
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  String _formatTime(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initialTask == null ? 'Create task' : 'Edit task'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            TextFormField(
              controller: _titleController,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Title',
                hintText: 'What should you remember?',
                border: OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter a task title.';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _bodyController,
              minLines: 3,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Details (optional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            Text('Reminder', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<ScheduleKind>(
              segments: const [
                ButtonSegment(value: ScheduleKind.once, label: Text('Once')),
                ButtonSegment(value: ScheduleKind.daily, label: Text('Daily')),
                ButtonSegment(
                  value: ScheduleKind.weekly,
                  label: Text('Weekly'),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (selection) {
                setState(() => _kind = selection.first);
              },
            ),
            const SizedBox(height: 12),
            Card.outlined(
              child: Column(
                children: [
                  if (_kind == ScheduleKind.once) ...[
                    ListTile(
                      leading: const Icon(Icons.calendar_today_outlined),
                      title: const Text('Date'),
                      subtitle: Text(
                        localizations.formatMediumDate(_reminderAt),
                      ),
                      onTap: _chooseDate,
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.schedule_outlined),
                      title: const Text('Time'),
                      subtitle: Text(
                        localizations.formatTimeOfDay(
                          TimeOfDay.fromDateTime(_reminderAt),
                        ),
                      ),
                      onTap: _chooseOnceTime,
                    ),
                  ] else ...[
                    ListTile(
                      leading: const Icon(Icons.schedule_outlined),
                      title: const Text('Time'),
                      subtitle: Text(
                        localizations.formatTimeOfDay(_recurringTime),
                      ),
                      onTap: _chooseRecurringTime,
                    ),
                    if (_kind == ScheduleKind.weekly) ...[
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final day in weekdayLabels.entries)
                              FilterChip(
                                label: Text(day.value),
                                selected: _weekdays.contains(day.key),
                                onSelected: (selected) {
                                  setState(() {
                                    if (selected) {
                                      _weekdays.add(day.key);
                                    } else if (_weekdays.length > 1) {
                                      _weekdays.remove(day.key);
                                    }
                                  });
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _kind == ScheduleKind.once
                  ? 'The default one-time reminder is two minutes from now.'
                  : 'Recurring reminders are calculated on this phone and work offline.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.notifications_active_outlined),
              label: const Text('Schedule reminder'),
            ),
          ],
        ),
      ),
    );
  }
}
