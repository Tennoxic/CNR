import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

void main() {
  test(
    'pair-code output does not expose the short-lived pairing code',
    () async {
      final directory = await Directory.systemTemp.createTemp('cnr-cli-test-');
      addTearDown(() => directory.delete(recursive: true));
      final dataPath = File('${directory.path}/router.json').path;

      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'bin/cnr.dart',
        'device',
        'pair-code',
        '--data',
        dataPath,
      ], workingDirectory: Directory.current.path);

      expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
      final output =
          jsonDecode(result.stdout as String) as Map<String, Object?>;
      expect(output, isNot(contains('code')));
      expect(output['router_id'], startsWith('router_'));
      expect(output['expires_at'], isA<String>());
    },
  );
}
