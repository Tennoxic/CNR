import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cnr_phone/domain/task_repository.dart';
import 'package:cnr_phone/infrastructure/router_sync_client.dart';
import 'package:cnr_phone/infrastructure/sync_store.dart';
import 'package:cnr_protocol/cnr_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes.dart';

void main() {
  test('pairs and pulls tasks through the direct LAN transport', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = SyncStore(preferences);
    final repository = InMemoryTaskRepository();
    final scheduler = FakeNotificationScheduler();
    final router = _FakeRouterServer();
    await router.start();
    addTearDown(() async {
      await router.stop();
      await scheduler.dispose();
    });
    final client = RouterSyncClient(
      store: store,
      repository: repository,
      scheduler: scheduler,
    );
    final qr = CnrPairingData(
      routerUrl: 'http://127.0.0.1:${router.port}',
      routerId: 'router_test',
      code: '123456',
    ).toUri().toString();

    await client.pairFromQr(rawQr: qr, name: 'CNR Phone');
    final result = await client.sync();

    expect(result.pulled, 1);
    expect((await repository.loadTasks()).single.title, 'Remote reminder');
    expect(
      store.loadConnection()?.routerUrl,
      'http://127.0.0.1:${router.port}',
    );
  });

  test('reports direct LAN Router health', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final store = SyncStore(preferences);
    final repository = InMemoryTaskRepository();
    final scheduler = FakeNotificationScheduler();
    final router = _FakeRouterServer();
    await router.start();
    addTearDown(() async {
      await router.stop();
      await scheduler.dispose();
    });
    final client = RouterSyncClient(
      store: store,
      repository: repository,
      scheduler: scheduler,
    );
    final qr = CnrPairingData(
      routerUrl: 'http://127.0.0.1:${router.port}',
      routerId: 'router_test',
      code: '123456',
    ).toUri().toString();

    await client.pairFromQr(rawQr: qr, name: 'CNR Phone');

    expect(await client.ping(), isTrue);
    await router.stop();
    expect(await client.ping(), isFalse);
  });
}

class _FakeRouterServer {
  HttpServer? _server;

  int get port => _server!.port;

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen((request) => unawaited(_handle(request)));
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }

  Future<void> _handle(HttpRequest request) async {
    final raw = await utf8.decoder.bind(request).join();
    final payload = raw.isEmpty ? <String, Object?>{} : jsonDecode(raw) as Map;
    request.response.headers.contentType = ContentType.json;
    if (request.method == 'GET' && request.uri.path == '/health') {
      request.response.write(
        jsonEncode({'status': 'ok', 'service': 'cnr-router'}),
      );
    } else if (request.method == 'POST' && request.uri.path == '/v1/pair') {
      request.response.write(
        jsonEncode({
          'router_id': 'router_test',
          'device_id': payload['device_id'],
          'device_token': 'device_token_test',
          'cursor': 'cursor_000000',
        }),
      );
    } else if (request.method == 'POST' && request.uri.path == '/v1/sync') {
      request.response.write(
        jsonEncode({
          'cursor': 'cursor_000001',
          'has_more': false,
          'changes': [
            {
              'entity': 'task',
              'action': 'upsert',
              'id': 'task_remote',
              'version': 1,
              'payload': {
                'id': 'task_remote',
                'title': 'Remote reminder',
                'body': '',
                'status': 'pending',
                'priority': 'normal',
                'source': 'codex',
                'created_at': '2026-08-25T18:00:00Z',
                'updated_at': '2026-08-25T18:00:00Z',
                'completed_at': null,
                'metadata': <String, String>{},
                'schedules': [
                  {
                    'id': 'schedule_remote',
                    'kind': 'once',
                    'at': DateTime.now()
                        .add(const Duration(hours: 1))
                        .toUtc()
                        .toIso8601String(),
                    'timezone': 'Europe/Istanbul',
                    'enabled': true,
                    'version': 1,
                  },
                ],
                'version': 1,
              },
            },
          ],
        }),
      );
    } else {
      request.response.statusCode = HttpStatus.notFound;
      request.response.write(
        jsonEncode({
          'error': {'message': 'Not found.'},
        }),
      );
    }
    await request.response.close();
  }
}
