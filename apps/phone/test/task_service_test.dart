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
