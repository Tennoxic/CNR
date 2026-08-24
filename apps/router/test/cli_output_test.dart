import 'package:cnr_router/cnr_router.dart';
import 'package:test/test.dart';

void main() {
  test('builds a terminal confirmation for a created task', () {
    final output = CliOutput.success(
      action: 'created',
      response: {
        'protocol_version': 1,
        'state': 'queued',
        'operation_id': 'op_cli_confirmation',
        'task': {
          'id': 'task_confirmation',
          'title': 'Review CNR',
          'schedules': [
            {
              'kind': 'once',
              'at': '2026-08-25T19:00:00+03:00',
              'timezone': 'Europe/Istanbul',
            },
          ],
        },
      },
    );

    expect(output['status'], 'success');
    expect(output['success'], isTrue);
    expect(output['action'], 'created');
    expect(output['task_id'], 'task_confirmation');
    expect(
      output['confirmation'],
      'Task "Review CNR" was added for '
      '2026-08-25T19:00:00+03:00 (Europe/Istanbul).',
    );
    expect(output['state'], 'queued');
  });

  test('rejects an incomplete mutation response', () {
    expect(
      () =>
          CliOutput.success(action: 'created', response: {'state': 'accepted'}),
      throwsA(isA<RouterServiceException>()),
    );
  });
}
