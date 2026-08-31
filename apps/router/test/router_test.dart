import 'dart:convert';
import 'dart:io';

import 'package:cnr_router/cnr_router.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late RouterService service;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cnr-router-test-');
    final store = await RouterStore.open('${directory.path}/router.json');
    service = RouterService(
      store: store,
      now: () => DateTime(2026, 8, 24, 18, 0),
    );
    await service.initialize();
  });

  tearDown(() async {
    await directory.delete(recursive: true);
  });

  test('creates a task idempotently', () async {
    final request = {
      'operation_id': 'op_1',
      'title': 'Review CNR',
      'body': 'Validate the Router.',
      'source': 'codex',
      'schedules': [
        {
          'id': 'schedule_1',
          'kind': 'once',
          'at': '2026-08-24T19:00:00+03:00',
          'timezone': 'Europe/Istanbul',
          'enabled': true,
        },
      ],
    };

    final first = await service.createTask(request);
    final second = await service.createTask(request);

    expect(first['task'], second['task']);
    expect(await service.listTasks(), hasLength(1));
  });

  test('generates an id when a create schedule omits one', () async {
    final request = _createRequest('op_generated_schedule')
      ..['schedules'] = [
        {
          'kind': 'once',
          'at': '2026-08-24T19:00:00+03:00',
          'timezone': 'Europe/Istanbul',
          'enabled': true,
        },
      ];

    final created = await service.createTask(request);
    final task = (created['task']! as Map).cast<String, Object?>();
    final schedule = (task['schedules']! as List).single as Map;

    expect(schedule['id'], startsWith('schedule_'));
  });

  test('rejects a stale update and preserves the task', () async {
    final created = await service.createTask(_createRequest('op_2'));
    final task = (created['task']! as Map).cast<String, Object?>();

    expect(
      () => service.updateTask(task['id']! as String, {
        'operation_id': 'op_update',
        'expected_version': 99,
        'title': 'Changed',
      }),
      throwsA(isA<RouterServiceException>()),
    );
    expect((await service.listTasks()).single['title'], 'Review CNR');
  });

  test(
    'enforces queue order and unlocks the next task on the next day',
    () async {
      final firstResponse = await service.createTask(
        _createQueueRequest('queue_create_1', position: 1),
      );
      final secondResponse = await service.createTask(
        _createQueueRequest('queue_create_2', position: 2),
      );
      final first = (firstResponse['task']! as Map).cast<String, Object?>();
      final second = (secondResponse['task']! as Map).cast<String, Object?>();

      expect(
        () => service.completeTask(second['id']! as String, {
          'operation_id': 'queue_complete_out_of_order',
          'expected_version': second['version'],
        }),
        throwsA(
          isA<RouterServiceException>().having(
            (error) => error.code,
            'code',
            'queue_blocked',
          ),
        ),
      );

      final completed = await service.completeTask(first['id']! as String, {
        'operation_id': 'queue_complete_1',
        'expected_version': first['version'],
      });
      final completedTask = (completed['task']! as Map).cast<String, Object?>();
      final unlocked = (completed['next_task']! as Map).cast<String, Object?>();

      expect(completedTask['status'], 'completed');
      expect(unlocked['id'], second['id']);
      expect(unlocked['version'], 2);
      expect(
        DateTime.parse(unlocked['available_at']! as String).toLocal(),
        DateTime(2026, 8, 25),
      );
      expect(
        (await service.listTasks()).map((task) => task['status']),
        containsAll(<String>['completed', 'pending']),
      );
    },
  );

  test('rejects duplicate positions inside one queue', () async {
    await service.createTask(
      _createQueueRequest('queue_duplicate_1', position: 1),
    );

    expect(
      () => service.createTask(
        _createQueueRequest('queue_duplicate_2', position: 1),
      ),
      throwsA(
        isA<RouterServiceException>().having(
          (error) => error.code,
          'code',
          'queue_conflict',
        ),
      ),
    );
  });

  test('pairs a device and syncs task changes', () async {
    final pairing = await service.createPairingCode();
    final paired = await service.completePairing({
      'code': pairing['code'],
      'device_id': 'phone_1',
      'name': 'CNR Phone',
    });
    final created = await service.createTask(_createRequest('op_3'));
    final pull = await service.pullSync(
      deviceId: 'phone_1',
      cursor: 'cursor_000000',
    );

    expect(paired['device_token'], isA<String>());
    expect(created['state'], 'queued');
    expect(pull['changes'], hasLength(1));
    expect(pull['cursor'], 'cursor_000001');
  });

  test('refreshes state written by a separate CLI process', () async {
    final secondService = RouterService(
      store: service.store,
      now: () => DateTime(2026, 8, 24, 18, 0),
    );
    await secondService.initialize();
    await secondService.createTask(_createRequest('op_external'));

    await service.refresh();

    expect(await service.listTasks(), hasLength(1));
  });

  test('direct LAN HTTP surface pairs and serves task changes', () async {
    final api = RouterApi(service);
    final pairing = await service.createPairingCode();

    final pairResponse = await api.call(
      Request(
        'POST',
        Uri.parse('http://localhost/v1/pair'),
        body: jsonEncode({
          'code': pairing['code'],
          'device_id': 'phone_http',
          'name': 'HTTP Phone',
        }),
      ),
    );
    expect(pairResponse.statusCode, 200);
    final pairBody = jsonDecode(await pairResponse.readAsString()) as Map;
    final deviceToken = pairBody['device_token']! as String;
    await service.createTask(_createRequest('op_http_sync'));

    final syncResponse = await api.call(
      Request(
        'POST',
        Uri.parse('http://localhost/v1/sync'),
        body: jsonEncode({
          'device_id': 'phone_http',
          'device_token': deviceToken,
          'cursor': 'cursor_000000',
        }),
      ),
    );

    expect(syncResponse.statusCode, 200);
    final syncBody = jsonDecode(await syncResponse.readAsString()) as Map;
    expect(syncBody['changes'], hasLength(1));
  });

  test(
    'paired device can complete the active queue task through HTTP',
    () async {
      final api = RouterApi(service);
      final pairing = await service.createPairingCode();
      final pairResponse = await api.call(
        Request(
          'POST',
          Uri.parse('http://localhost/v1/pair'),
          body: jsonEncode({
            'code': pairing['code'],
            'device_id': 'phone_complete',
            'name': 'HTTP Phone',
          }),
        ),
      );
      final pairBody = jsonDecode(await pairResponse.readAsString()) as Map;
      final deviceToken = pairBody['device_token']! as String;
      final firstResponse = await service.createTask(
        _createQueueRequest('http_queue_1', position: 1),
      );
      await service.createTask(
        _createQueueRequest('http_queue_2', position: 2),
      );
      final first = (firstResponse['task']! as Map).cast<String, Object?>();

      final completeResponse = await api.call(
        Request(
          'POST',
          Uri.parse('http://localhost/v1/tasks/${first['id']}/complete'),
          body: jsonEncode({
            'device_id': 'phone_complete',
            'device_token': deviceToken,
            'operation_id': 'http_queue_complete_1',
            'expected_version': first['version'],
          }),
        ),
      );
      final completeBody =
          jsonDecode(await completeResponse.readAsString()) as Map;

      expect(completeResponse.statusCode, 200);
      expect((completeBody['task'] as Map)['status'], 'completed');
      expect(completeBody['next_task'], isA<Map>());
    },
  );
}

Map<String, Object?> _createRequest(String operationId) => {
  'operation_id': operationId,
  'title': 'Review CNR',
  'body': '',
  'source': 'codex',
  'schedules': [
    {
      'id': 'schedule_$operationId',
      'kind': 'once',
      'at': '2026-08-24T19:00:00+03:00',
      'timezone': 'Europe/Istanbul',
      'enabled': true,
    },
  ],
};

Map<String, Object?> _createQueueRequest(
  String operationId, {
  required int position,
}) => {
  ..._createRequest(operationId),
  'queue_id': 'learning-week-test',
  'queue_position': position,
};
