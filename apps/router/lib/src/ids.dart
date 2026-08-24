import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

final _random = Random.secure();

String createId(String prefix) {
  final timestamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
  final entropy = _random.nextInt(1 << 32).toRadixString(36);
  return '${prefix}_$timestamp$entropy';
}

String createToken() {
  final bytes = List<int>.generate(32, (_) => _random.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

String hashToken(String token) {
  return sha256.convert(utf8.encode(token)).toString();
}

String createPairingCode() {
  return List<String>.generate(6, (_) => _random.nextInt(10).toString()).join();
}
