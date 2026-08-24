import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

import 'api.dart';
import 'router_service.dart';

class RouterServer {
  RouterServer(this.service);

  final RouterService service;
  HttpServer? _server;

  Future<HttpServer> start({
    String host = '127.0.0.1',
    int port = 39271,
  }) async {
    if (_server != null) return _server!;
    await service.initialize();
    final handler = const Pipeline()
        .addMiddleware(logRequests())
        .addHandler(RouterApi(service).call);
    _server = await shelf_io.serve(handler, host, port, shared: true);
    return _server!;
  }

  static Future<String> advertisedHost({
    required String bindHost,
    String? preferredHost,
  }) async {
    final preferred = preferredHost?.trim();
    if (preferred != null && preferred.isNotEmpty) return preferred;
    return bindHost;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }
}
