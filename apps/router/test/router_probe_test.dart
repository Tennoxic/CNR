import 'dart:io';

import 'package:cnr_router/cnr_router.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late RouterService service;
  late RouterServer server;
  late HttpServer httpServer;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cnr-probe-test-');
    final store = await RouterStore.open('${directory.path}/router.json');
    service = RouterService(store: store);
    await service.initialize();
    server = RouterServer(service);
    httpServer = await server.start(host: '127.0.0.1', port: 0);
  });

  tearDown(() async {
    await server.stop();
    await directory.delete(recursive: true);
  });

  test('reports a running Router health endpoint', () async {
    final result = await RouterProbe.ping(port: httpServer.port);

    expect(result['status'], 'ok');
    expect(result['reachable'], isTrue);
    expect((result['health']! as Map)['service'], 'cnr-router');
  });
}
