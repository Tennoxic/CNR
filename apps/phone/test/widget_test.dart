import 'package:cnr_phone/application/task_service.dart';
import 'package:cnr_phone/domain/task.dart';
import 'package:cnr_phone/domain/task_repository.dart';
import 'package:cnr_phone/presentation/cnr_app.dart';
import 'package:cnr_phone/presentation/router_status_indicator.dart';
import 'package:cnr_phone/presentation/task_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fakes.dart';

void main() {
  testWidgets('shows the local reminder empty state', (tester) async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final service = TaskService(
      repository: InMemoryTaskRepository(),
      scheduler: scheduler,
      timezone: 'Europe/Istanbul',
    );

    await tester.pumpWidget(CnrApp(service: service, scheduler: scheduler));
    await tester.pumpAndSettle();

    expect(find.text('Today'), findsNWidgets(2));
    expect(find.text('Local-first mode'), findsOneWidget);
    expect(find.text('No tasks yet'), findsOneWidget);
    expect(find.text('Create task'), findsOneWidget);
  });

  testWidgets('creates a task from the reminder form', (tester) async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final service = TaskService(
      repository: InMemoryTaskRepository(),
      scheduler: scheduler,
      timezone: 'Europe/Istanbul',
      idGenerator: () => 'task_test',
    );

    await tester.pumpWidget(CnrApp(service: service, scheduler: scheduler));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create task'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Review CNR');
    await tester.tap(find.text('Schedule reminder'));
    await tester.pumpAndSettle();

    expect(find.text('Review CNR'), findsOneWidget);
    expect(scheduler.scheduled, hasLength(1));
  });

  testWidgets('deletes a task locally from the task card', (tester) async {
    final scheduler = FakeNotificationScheduler();
    addTearDown(scheduler.dispose);
    final repository = InMemoryTaskRepository();
    final service = TaskService(
      repository: repository,
      scheduler: scheduler,
      timezone: 'Europe/Istanbul',
    );
    await service.createTask(
      title: 'Delete locally',
      body: '',
      reminderAt: DateTime.now().add(const Duration(minutes: 5)),
    );

    await tester.pumpWidget(CnrApp(service: service, scheduler: scheduler));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete task'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete task'));
    await tester.pumpAndSettle();
    expect(find.text('Delete task?'), findsOneWidget);
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();

    expect(await repository.loadTasks(), isEmpty);
    expect(find.text('No tasks yet'), findsOneWidget);
  });

  testWidgets('shows every scheduled reminder inside one task card', (
    tester,
  ) async {
    final now = DateTime.now();
    final task = Task(
      id: 'task_daily_check_in',
      title: 'Daily check-in',
      body: 'Keep the plan moving.',
      status: TaskStatus.pending,
      createdAt: now,
      updatedAt: now,
      schedules: [
        _dailySchedule('schedule_09', '09:00'),
        _dailySchedule('schedule_16', '16:00'),
        _dailySchedule('schedule_19', '19:00'),
        _dailySchedule('schedule_22', '22:00'),
      ],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskCard(
            task: task,
            onTap: () {},
            onComplete: () {},
            onSnooze: () {},
            onDelete: () {},
          ),
        ),
      ),
    );

    expect(find.text('Scheduled reminders'), findsOneWidget);
    expect(find.text('Daily · 09:00'), findsOneWidget);
    expect(find.text('Daily · 16:00'), findsOneWidget);
    expect(find.text('Daily · 19:00'), findsOneWidget);
    expect(find.text('Daily · 22:00'), findsOneWidget);
  });

  testWidgets('shows a queue task as locked without action buttons', (
    tester,
  ) async {
    final now = DateTime.now();
    final task = Task(
      id: 'locked_task',
      title: 'Locked queue task',
      body: '',
      status: TaskStatus.pending,
      createdAt: now,
      updatedAt: now,
      queueId: 'learning',
      queuePosition: 2,
      schedules: [_dailySchedule('locked_schedule', '09:00')],
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TaskCard(
            task: task,
            locked: true,
            onTap: () {},
            onComplete: null,
            onSnooze: null,
            onDelete: null,
          ),
        ),
      ),
    );

    expect(find.text('Locked'), findsOneWidget);
    expect(
      find.text('Locked until the previous queue task is completed.'),
      findsOneWidget,
    );
    expect(find.text('Complete'), findsNothing);
  });

  testWidgets('changes the Router indicator between available states', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: RouterStatusIndicator(connected: false)),
      ),
    );
    expect(find.byTooltip('Router unavailable'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: RouterStatusIndicator(connected: true)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byTooltip('Router connected'), findsOneWidget);
  });
}

TaskSchedule _dailySchedule(String id, String timeOfDay) => TaskSchedule(
  id: id,
  kind: ScheduleKind.daily,
  timeOfDay: timeOfDay,
  timezone: 'Europe/Istanbul',
);
