import '../domain/notification_scheduler.dart';
import '../domain/task.dart';
import '../domain/task_repository.dart';

class TaskService {
  TaskService({
    required TaskRepository repository,
    required NotificationScheduler scheduler,
    required String timezone,
    DateTime Function()? now,
    String Function()? idGenerator,
  }) : this._internal(repository, scheduler, timezone, now, idGenerator);

  TaskService._internal(
    this._repository,
    this._scheduler,
    this._timezone,
    DateTime Function()? now,
    String Function()? idGenerator,
  ) : _now = now ?? DateTime.now,
      _idGenerator = idGenerator ?? _defaultIdGenerator;

  final TaskRepository _repository;
  final NotificationScheduler _scheduler;
  final String _timezone;
  final DateTime Function() _now;
  final String Function() _idGenerator;

  Future<List<Task>> loadTasks() => _repository.loadTasks();

  Future<Task> createTask({
    required String title,
    required String body,
    DateTime? reminderAt,
    List<TaskSchedule>? schedules,
    TaskSource source = TaskSource.phone,
  }) async {
    final normalizedTitle = title.trim();
    if (normalizedTitle.isEmpty) {
      throw const TaskValidationException('A task title is required.');
    }
    if (schedules == null && reminderAt == null) {
      throw const TaskValidationException('At least one schedule is required.');
    }

    final now = _now();
    final taskId = _idGenerator();
    final requestedSchedules =
        schedules ??
        [
          TaskSchedule(
            id: 'schedule_$taskId',
            kind: ScheduleKind.once,
            at: reminderAt,
            timezone: _timezone,
          ),
        ];
    final normalizedSchedules = requestedSchedules
        .asMap()
        .entries
        .map(
          (entry) => entry.value.copyWith(
            id: entry.value.id.trim().isEmpty
                ? 'schedule_${taskId}_${entry.key}'
                : entry.value.id,
            timezone: entry.value.timezone.trim().isEmpty
                ? _timezone
                : entry.value.timezone,
          ),
        )
        .toList(growable: false);
    final task = Task(
      id: taskId,
      title: normalizedTitle,
      body: body.trim(),
      status: TaskStatus.pending,
      source: source,
      createdAt: now,
      updatedAt: now,
      schedules: normalizedSchedules,
    );

    final scheduleErrors = normalizedSchedules
        .expand(validateSchedule)
        .toList(growable: false);
    if (scheduleErrors.isNotEmpty) {
      throw TaskValidationException(scheduleErrors.join('; '));
    }
    if (nextTaskOccurrence(task, from: now) == null) {
      throw const TaskValidationException(
        'The reminder must have a future occurrence.',
      );
    }

    await _repository.saveTask(task);
    for (final schedule in task.schedules.where((item) => item.enabled)) {
      await _scheduler.schedule(task, schedule);
    }
    return task;
  }

  Future<Task> completeTask(Task task) async {
    final tasks = await _repository.loadTasks();
    if (task.queueId != null && !isQueueTaskActive(task, tasks, from: _now())) {
      throw const TaskValidationException(
        'Only the active queue task can be completed.',
      );
    }
    await _cancelSchedules(task);
    final now = _now();
    final completed = task.copyWith(
      status: TaskStatus.completed,
      updatedAt: now,
      completedAt: now,
      schedules: _disableSchedules(task.schedules),
      version: task.version + 1,
    );
    await _repository.saveTask(completed);
    if (task.queueId != null) {
      final next = nextQueueTask(task, tasks);
      final unlocked = next == null || isTerminalTask(next)
          ? null
          : next.copyWith(
              availableAt: nextLocalDayStart(now),
              updatedAt: now,
              version: next.version + 1,
            );
      if (unlocked != null) await _repository.saveTask(unlocked);
      final updatedTasks = [
        ...tasks.where((item) => item.id != task.id && item.id != next?.id),
        completed,
        ...?unlocked == null ? null : [unlocked],
      ];
      await _scheduler.rescheduleAll(schedulableTasks(updatedTasks, from: now));
    }
    return completed;
  }

  Future<Task> updateTask(
    Task task, {
    required String title,
    required String body,
    required List<TaskSchedule> schedules,
  }) async {
    final normalizedTitle = title.trim();
    if (normalizedTitle.isEmpty) {
      throw const TaskValidationException('A task title is required.');
    }
    final normalizedSchedules = schedules
        .asMap()
        .entries
        .map(
          (entry) => entry.value.copyWith(
            id: entry.value.id.trim().isEmpty
                ? 'schedule_${task.id}_${entry.key}'
                : entry.value.id,
            timezone: entry.value.timezone.trim().isEmpty
                ? _timezone
                : entry.value.timezone,
          ),
        )
        .toList(growable: false);
    final updated = task.copyWith(
      title: normalizedTitle,
      body: body.trim(),
      schedules: normalizedSchedules,
      updatedAt: _now(),
      version: task.version + 1,
    );
    final errors = normalizedSchedules.expand(validateSchedule).toList();
    if (errors.isNotEmpty) {
      throw TaskValidationException(errors.join('; '));
    }
    if (nextTaskOccurrence(updated, from: _now()) == null) {
      throw const TaskValidationException(
        'The reminder must have a future occurrence.',
      );
    }
    await _cancelSchedules(task);
    await _repository.saveTask(updated);
    for (final schedule in updated.schedules.where((item) => item.enabled)) {
      await _scheduler.schedule(updated, schedule);
    }
    return updated;
  }

  Future<Task> snoozeTask(
    Task task, {
    Duration duration = const Duration(minutes: 10),
  }) async {
    final tasks = await _repository.loadTasks();
    if (task.queueId != null && !isQueueTaskActive(task, tasks, from: _now())) {
      throw const TaskValidationException(
        'Only the active queue task can be snoozed.',
      );
    }
    await _cancelSchedules(task);
    final now = _now();
    final snoozedSchedule = TaskSchedule(
      id: 'schedule_${task.id}_snooze_${now.millisecondsSinceEpoch}',
      at: now.add(duration),
      timezone: _timezone,
    );
    final preservedSchedules = task.queueId == null
        ? const <TaskSchedule>[]
        : task.schedules
              .where((item) => item.kind != ScheduleKind.once)
              .toList(growable: false);
    final snoozed = task.copyWith(
      status: TaskStatus.snoozed,
      updatedAt: now,
      schedules: [
        ...preservedSchedules.isEmpty && task.queueId != null
            ? task.schedules
            : preservedSchedules,
        snoozedSchedule,
      ],
      clearCompletedAt: true,
      version: task.version + 1,
    );
    await _repository.saveTask(snoozed);
    await _scheduler.schedule(snoozed, snoozedSchedule);
    return snoozed;
  }

  Future<Task> cancelTask(Task task) async {
    await _cancelSchedules(task);
    final cancelled = task.copyWith(
      status: TaskStatus.cancelled,
      updatedAt: _now(),
      schedules: _disableSchedules(task.schedules),
      version: task.version + 1,
    );
    await _repository.saveTask(cancelled);
    return cancelled;
  }

  Future<void> deleteTask(Task task) async {
    if (task.queueId != null) {
      throw const TaskValidationException(
        'Queued tasks cannot be deleted; complete the queue in order.',
      );
    }
    await _cancelSchedules(task);
    await _repository.deleteTask(task.id);
  }

  Future<int> purgeExpiredTasks({
    Duration retention = const Duration(days: 3),
  }) async {
    final now = _now();
    final cutoff = now.subtract(retention);
    final tasks = await _repository.loadTasks();
    final expired = tasks.where((task) {
      if (task.queueId != null) return false;
      final terminal =
          task.status == TaskStatus.completed ||
          task.status == TaskStatus.cancelled ||
          task.status == TaskStatus.archived;
      final reference = task.completedAt ?? task.updatedAt;
      if (terminal) return reference.isBefore(cutoff);
      return nextTaskOccurrence(task, from: now) == null &&
          task.updatedAt.isBefore(cutoff);
    });
    var deleted = 0;
    for (final task in expired) {
      await deleteTask(task);
      deleted += 1;
    }
    return deleted;
  }

  Future<void> rescheduleAll(Iterable<Task> tasks) {
    return _scheduler.rescheduleAll(schedulableTasks(tasks, from: _now()));
  }

  Future<void> _cancelSchedules(Task task) async {
    for (final schedule in task.schedules.where((item) => item.enabled)) {
      await _scheduler.cancel(schedule);
    }
  }

  List<TaskSchedule> _disableSchedules(List<TaskSchedule> schedules) {
    return schedules
        .map((schedule) => schedule.copyWith(enabled: false))
        .toList(growable: false);
  }

  static String _defaultIdGenerator() {
    return 'task_${DateTime.now().microsecondsSinceEpoch}';
  }
}

class TaskValidationException implements Exception {
  const TaskValidationException(this.message);

  final String message;

  @override
  String toString() => message;
}
