import 'package:cnr_phone/application/task_service.dart';
import 'package:cnr_phone/domain/task.dart';
import 'package:cnr_phone/domain/task_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  final now = DateTime(2026, 8, 24, 20, 0);

  TaskService createService({FakeNotificationScheduler? scheduler}) {
    return TaskService(
      repository: InMemoryTaskRepository(),
      scheduler: scheduler ?? FakeNotificationScheduler(),
      timezone: 'Europe/Istanbul',
      now: () => now,
      idGenerator: () => 'task_test',
    );
  }

  test('creates a pending task and schedules its reminder', () async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final service = createService(scheduler: scheduler);

    final task = await service.createTask(
      title: '  Review CNR  ',
      body: 'Validate the notification path.',
      reminderAt: now.add(const Duration(minutes: 2)),
    );

    expect(task.title, 'Review CNR');
    expect(task.status, TaskStatus.pending);
    expect(task.schedules.single.timezone, 'Europe/Istanbul');
    expect(scheduler.scheduled.single.id, 'schedule_task_test');
  });

  test('rejects an empty title and a past reminder', () async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final service = createService(scheduler: scheduler);

    expect(
      () => service.createTask(
        title: ' ',
        body: '',
        reminderAt: now.add(const Duration(minutes: 2)),
      ),
      throwsA(isA<TaskValidationException>()),
    );
    expect(
      () => service.createTask(
        title: 'Past',
        body: '',
        reminderAt: now.subtract(const Duration(minutes: 1)),
      ),
      throwsA(isA<TaskValidationException>()),
    );
  });

  test('completing a task cancels and disables its reminder', () async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final service = createService(scheduler: scheduler);
    final task = await service.createTask(
      title: 'Complete me',
      body: '',
      reminderAt: now.add(const Duration(minutes: 2)),
    );

    final completed = await service.completeTask(task);

    expect(completed.status, TaskStatus.completed);
    expect(completed.schedules.single.enabled, isFalse);
    expect(scheduler.cancelled, hasLength(1));
  });

  test(
    'queue completion unlocks the next task for the next local day',
    () async {
      final scheduler = FakeNotificationScheduler();
      addTearDown(scheduler.dispose);
      final first = _queueTask(
        id: 'queue_first',
        position: 1,
        status: TaskStatus.pending,
        scheduleId: 'queue_first_schedule',
      );
      final second = _queueTask(
        id: 'queue_second',
        position: 2,
        status: TaskStatus.pending,
        scheduleId: 'queue_second_schedule',
      );
      final repository = InMemoryTaskRepository([first, second]);
      final service = TaskService(
        repository: repository,
        scheduler: scheduler,
        timezone: 'Europe/Istanbul',
        now: () => now,
      );

      expect(
        () => service.completeTask(second),
        throwsA(isA<TaskValidationException>()),
      );

      final completed = await service.completeTask(first);
      final savedTasks = await repository.loadTasks();
      final unlocked = savedTasks.singleWhere((task) => task.id == second.id);

      expect(completed.status, TaskStatus.completed);
      expect(unlocked.availableAt, DateTime(2026, 8, 25));
      expect(unlocked.status, TaskStatus.pending);
    },
  );

  test('queue snooze keeps the four daily reminders', () async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final task = Task(
      id: 'queue_snooze',
      title: 'Snooze queue task',
      body: '',
      status: TaskStatus.pending,
      createdAt: now,
      updatedAt: now,
      queueId: 'learning',
      queuePosition: 1,
      schedules: [
        _daily('queue_09', '09:00'),
        _daily('queue_13', '13:00'),
        _daily('queue_18', '18:00'),
        _daily('queue_23', '23:00'),
      ],
    );
    final service = TaskService(
      repository: InMemoryTaskRepository([task]),
      scheduler: scheduler,
      timezone: 'Europe/Istanbul',
      now: () => now,
    );

    final snoozed = await service.snoozeTask(task);

    expect(snoozed.status, TaskStatus.snoozed);
    expect(
      snoozed.schedules.where(
        (schedule) => schedule.kind == ScheduleKind.daily,
      ),
      hasLength(4),
    );
    expect(
      snoozed.schedules.where((schedule) => schedule.kind == ScheduleKind.once),
      hasLength(1),
    );
  });

  test(
    'rescheduleAll passes only the active queue head to the scheduler',
    () async {
      final scheduler = FakeNotificationScheduler();
      addTearDown(scheduler.dispose);
      final first = _queueTask(
        id: 'queue_head',
        position: 1,
        status: TaskStatus.pending,
        scheduleId: 'queue_head_schedule',
      );
      final second = _queueTask(
        id: 'queue_locked',
        position: 2,
        status: TaskStatus.pending,
        scheduleId: 'queue_locked_schedule',
      );
      final service = createService(scheduler: scheduler);

      await service.rescheduleAll([first, second]);

      expect(scheduler.rescheduledTasks.map((task) => task.id), ['queue_head']);
    },
  );

  test('snoozing replaces the reminder with a ten-minute schedule', () async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final service = createService(scheduler: scheduler);
    final task = await service.createTask(
      title: 'Snooze me',
      body: '',
      reminderAt: now.add(const Duration(minutes: 2)),
    );

    final snoozed = await service.snoozeTask(task);

    expect(snoozed.status, TaskStatus.snoozed);
    expect(snoozed.schedules.single.at, now.add(const Duration(minutes: 10)));
    expect(scheduler.cancelled, hasLength(1));
    expect(scheduler.scheduled, hasLength(2));
  });

  test('deletes a task only from the local repository', () async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final repository = InMemoryTaskRepository();
    final service = TaskService(
      repository: repository,
      scheduler: scheduler,
      timezone: 'Europe/Istanbul',
      now: () => now,
      idGenerator: () => 'task_delete',
    );
    final task = await service.createTask(
      title: 'Delete me',
      body: '',
      reminderAt: now.add(const Duration(minutes: 2)),
    );

    await service.deleteTask(task);

    expect(await repository.loadTasks(), isEmpty);
    expect(scheduler.cancelled, hasLength(1));
  });

  test(
    'purges terminal tasks older than three days and keeps recent tasks',
    () async {
      final scheduler = FakeNotificationScheduler();
      addTearDown(scheduler.dispose);
      final oldDate = now.subtract(const Duration(days: 4));
      final recentDate = now.subtract(const Duration(days: 1));
      final oldCompleted = Task(
        id: 'old_completed',
        title: 'Old completed',
        body: '',
        status: TaskStatus.completed,
        createdAt: oldDate,
        updatedAt: oldDate,
        completedAt: oldDate,
        schedules: [
          TaskSchedule(
            id: 'old_schedule',
            timezone: 'Europe/Istanbul',
            enabled: false,
          ),
        ],
      );
      final recentCompleted = Task(
        id: 'recent_completed',
        title: 'Recent completed',
        body: '',
        status: TaskStatus.completed,
        createdAt: recentDate,
        updatedAt: recentDate,
        completedAt: recentDate,
        schedules: [
          TaskSchedule(
            id: 'recent_schedule',
            timezone: 'Europe/Istanbul',
            enabled: false,
          ),
        ],
      );
      final futureTask = Task(
        id: 'future_task',
        title: 'Future task',
        body: '',
        status: TaskStatus.pending,
        createdAt: oldDate,
        updatedAt: oldDate,
        schedules: [
          TaskSchedule(
            id: 'future_schedule',
            at: now.add(const Duration(days: 1)),
            timezone: 'Europe/Istanbul',
          ),
        ],
      );
      final repository = InMemoryTaskRepository([
        oldCompleted,
        recentCompleted,
        futureTask,
      ]);
      final service = TaskService(
        repository: repository,
        scheduler: scheduler,
        timezone: 'Europe/Istanbul',
        now: () => now,
      );

      expect(await service.purgeExpiredTasks(), 1);
      expect(
        (await repository.loadTasks()).map((task) => task.id),
        containsAll(<String>['future_task', 'recent_completed']),
      );
      expect(
        (await repository.loadTasks()).map((task) => task.id),
        isNot(contains('old_completed')),
      );
    },
  );
}

Task _queueTask({
  required String id,
  required int position,
  required TaskStatus status,
  required String scheduleId,
}) => Task(
  id: id,
  title: id,
  body: '',
  status: status,
  createdAt: DateTime(2026, 8, 24, 8),
  updatedAt: DateTime(2026, 8, 24, 8),
  queueId: 'learning',
  queuePosition: position,
  schedules: [_daily(scheduleId, '09:00')],
);

TaskSchedule _daily(String id, String timeOfDay) => TaskSchedule(
  id: id,
  kind: ScheduleKind.daily,
  timeOfDay: timeOfDay,
  timezone: 'Europe/Istanbul',
);
