class CnrPairingData {
  const CnrPairingData({
    required this.routerUrl,
    required this.routerId,
    required this.code,
  });

  final String routerUrl;
  final String routerId;
  final String code;

  Uri get routerUri => normalizeRouterUri(Uri.parse(routerUrl));

  Uri toUri() => Uri(
    scheme: 'cnr',
    host: 'pair',
    queryParameters: {
      'router': routerUri.toString(),
      'router_id': routerId,
      'code': code,
    },
  );

  factory CnrPairingData.parse(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme != 'cnr' || uri.host != 'pair') {
      throw const FormatException('This is not a valid CNR pairing QR.');
    }
    final router = uri.queryParameters['router'];
    final routerId = uri.queryParameters['router_id'];
    final code = uri.queryParameters['code'];
    if (_blank(router) || _blank(routerId) || _blank(code)) {
      throw const FormatException('The CNR pairing QR is incomplete.');
    }
    final routerUri = Uri.tryParse(router!);
    if (routerUri == null || !_isRouterScheme(routerUri.scheme)) {
      throw const FormatException('The CNR Router URL is invalid.');
    }
    return CnrPairingData(
      routerUrl: normalizeRouterUri(routerUri).toString(),
      routerId: routerId!,
      code: code!,
    );
  }

  static Uri normalizeRouterUri(Uri uri) {
    if (!_isRouterScheme(uri.scheme)) {
      throw const FormatException('The Router URL must use http or https.');
    }
    if (uri.host.isEmpty) {
      throw const FormatException('The Router URL must include a host.');
    }
    return uri.replace(path: uri.path == '/' ? '' : uri.path);
  }

  static bool _blank(String? value) => value == null || value.trim().isEmpty;

  static bool _isRouterScheme(String scheme) =>
      scheme == 'http' || scheme == 'https';
}
