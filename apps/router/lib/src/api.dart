import 'dart:convert';

import 'package:shelf/shelf.dart';

import 'ids.dart';
import 'router_service.dart';

class RouterApi {
  RouterApi(this.service);

  final RouterService service;

  Future<Response> call(Request request) async {
    final requestId = createId('req');
    try {
      await service.refresh();
      return await _dispatch(request, requestId);
    } on RouterServiceException catch (error) {
      return _errorResponse(requestId, error);
    } on FormatException catch (error) {
      return _errorResponse(
        requestId,
        RouterServiceException('invalid_json', error.message),
      );
    } on Object catch (error) {
      return _errorResponse(
        requestId,
        RouterServiceException('internal_error', '$error', retryable: true),
        status: 500,
      );
    }
  }

  Future<Response> _dispatch(Request request, String requestId) async {
    final segments = request.url.pathSegments
        .where((item) => item.isNotEmpty)
        .toList();
    if (request.method == 'GET' && _same(segments, ['health'])) {
      return _ok(requestId, await service.health());
    }
    if (request.method == 'GET' && _same(segments, ['v1', 'status'])) {
      return _ok(requestId, await service.health());
    }
    if (request.method == 'POST' && _same(segments, ['v1', 'pair'])) {
      return _ok(
        requestId,
        await service.completePairing(await _jsonBody(request)),
      );
    }
    if (request.method == 'POST' && _same(segments, ['v1', 'sync'])) {
      final payload = await _jsonBody(request);
      return _ok(
        requestId,
        await service.pullSync(
          deviceId: _requiredString(payload, 'device_id'),
          deviceToken: _requiredString(payload, 'device_token'),
          cursor: _requiredString(payload, 'cursor'),
        ),
      );
    }
    if (request.method == 'POST' &&
        segments.length == 4 &&
        segments[0] == 'v1' &&
        segments[1] == 'tasks' &&
        segments[3] == 'complete') {
      final payload = await _jsonBody(request);
      return _ok(
        requestId,
        await service.completeTaskFromDevice(segments[2], payload),
      );
    }
    throw const RouterServiceException('not_found', 'Endpoint was not found.');
  }

  Future<Map<String, Object?>> _jsonBody(Request request) async {
    final raw = await request.readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const RouterServiceException(
        'invalid_json',
        'The request body must be a JSON object.',
      );
    }
    return decoded.map((key, value) => MapEntry(key.toString(), value));
  }

  Response _ok(
    String requestId,
    Map<String, Object?> payload, {
    int status = 200,
  }) {
    return Response(
      status,
      body: jsonEncode({
        'request_id': requestId,
        'protocol_version': 1,
        ...payload,
      }),
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }

  Response _errorResponse(
    String requestId,
    RouterServiceException error, {
    int? status,
  }) {
    final resolvedStatus =
        status ??
        switch (error.code) {
          'unauthorized' => 401,
          'forbidden_device' => 403,
          'not_found' => 404,
          'version_conflict' => 409,
          'queue_blocked' || 'queue_conflict' => 409,
          'invalid_json' ||
          'invalid_request' ||
          'invalid_task' ||
          'invalid_schedule' ||
          'invalid_pairing_code' => 400,
          _ => 500,
        };
    return Response(
      resolvedStatus,
      body: jsonEncode({
        'request_id': requestId,
        'protocol_version': 1,
        'error': {
          'code': error.code,
          'message': error.message,
          'retryable': error.retryable,
          'details': <String, Object?>{},
        },
      }),
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }

  bool _same(List<String> actual, List<String> expected) {
    if (actual.length != expected.length) return false;
    for (var index = 0; index < actual.length; index++) {
      if (actual[index] != expected[index]) return false;
    }
    return true;
  }

  String _requiredString(Map<String, Object?> values, String key) {
    final value = values[key];
    if (value is! String || value.trim().isEmpty) {
      throw RouterServiceException('invalid_request', '$key is required.');
    }
    return value;
  }
}
