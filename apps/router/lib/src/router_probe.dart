import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'router_service.dart';

/// Checks the reachability of a running local Router without changing state.
class RouterProbe {
  const RouterProbe._();

  static Future<Map<String, Object?>> ping({
    String host = '127.0.0.1',
    int port = 39271,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    try {
      final request = await client.getUrl(
        Uri(scheme: 'http', host: host, port: port, path: '/health'),
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != HttpStatus.ok) {
        throw const RouterServiceException(
          'router_unavailable',
          'The CNR Router health endpoint returned an error.',
          retryable: true,
        );
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map) {
        throw const RouterServiceException(
          'router_unavailable',
          'The CNR Router health response was invalid.',
          retryable: true,
        );
      }
      return {
        'status': 'ok',
        'reachable': true,
        'host': host,
        'port': port,
        'health': decoded.map((key, value) => MapEntry(key.toString(), value)),
      };
    } on RouterServiceException {
      rethrow;
    } on Object {
      throw RouterServiceException(
        'router_unavailable',
        'The CNR Router is not reachable at $host:$port.',
        retryable: true,
      );
    } finally {
      client.close(force: true);
    }
  }
}
