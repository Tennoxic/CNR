import 'package:cnr_protocol/cnr_protocol.dart';
import 'package:test/test.dart';

void main() {
  final now = DateTime(2026, 8, 24, 18, 0);

  test('round trips recurring task JSON', () {
    final task = Task(
      id: 'task_1',
      title: 'Review CNR',
      body: 'Check the next slice.',
      status: TaskStatus.pending,
      priority: TaskPriority.high,
      source: TaskSource.codex,
      createdAt: now,
      updatedAt: now,
      schedules: [
        const TaskSchedule(
          id: 'schedule_1',
          kind: ScheduleKind.weekly,
          timeOfDay: '19:00',
          weekdays: [1, 3],
          timezone: 'Europe/Istanbul',
        ),
      ],
    );

    final decoded = Task.fromJson(task.toJson());
    expect(decoded.title, task.title);
    expect(decoded.priority, TaskPriority.high);
    expect(decoded.schedules.single.kind, ScheduleKind.weekly);
    expect(decoded.schedules.single.weekdays, [1, 3]);
  });

  test('calculates daily and weekly occurrences', () {
    const daily = TaskSchedule(
      id: 'daily',
      kind: ScheduleKind.daily,
      timeOfDay: '19:00',
      timezone: 'Europe/Istanbul',
    );
    const weekly = TaskSchedule(
      id: 'weekly',
      kind: ScheduleKind.weekly,
      timeOfDay: '17:30',
      weekdays: [1, 3],
      timezone: 'Europe/Istanbul',
    );

    expect(nextOccurrence(daily, from: now), DateTime(2026, 8, 24, 19));
    expect(nextOccurrence(weekly, from: now), DateTime(2026, 8, 26, 17, 30));
    expect(
      nextOccurrence(weekly, from: now.add(const Duration(hours: 1))),
      DateTime(2026, 8, 26, 17, 30),
    );
  });

  test('rejects invalid weekly schedules', () {
    const schedule = TaskSchedule(
      id: 'bad',
      kind: ScheduleKind.weekly,
      timeOfDay: '25:90',
      timezone: 'Europe/Istanbul',
    );
    expect(validateSchedule(schedule), isNotEmpty);
  });

  test('round trips a direct LAN pairing QR without device credentials', () {
    final original = CnrPairingData(
      routerUrl: 'http://192.168.1.20:39271',
      routerId: 'router_1',
      code: '123456',
    );

    final decoded = CnrPairingData.parse(original.toUri().toString());

    expect(decoded.routerUri.toString(), 'http://192.168.1.20:39271');
    expect(decoded.routerId, original.routerId);
    expect(decoded.code, original.code);
  });

  test('rejects a pairing QR with a non-http Router scheme', () {
    expect(
      () => CnrPairingData.parse(
        'cnr://pair?router=ftp%3A%2F%2Fexample.test&router_id=router&code=123456',
      ),
      throwsFormatException,
    );
  });
}
