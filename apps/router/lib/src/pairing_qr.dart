import 'dart:io';

import 'package:qr/qr.dart';

class PairingQr {
  const PairingQr._();

  static Future<void> writeSvg({
    required String data,
    required String outputPath,
  }) async {
    final qrCode = QrCode.fromData(
      data: data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    );
    final image = QrImage(qrCode);
    const quietZone = 4;
    const moduleSize = 10;
    final size = (image.moduleCount + quietZone * 2) * moduleSize;
    final path = File(outputPath);
    await path.parent.create(recursive: true);

    final modules = StringBuffer();
    for (var row = 0; row < image.moduleCount; row++) {
      for (var column = 0; column < image.moduleCount; column++) {
        if (!image.isDark(row, column)) continue;
        final x = (column + quietZone) * moduleSize;
        final y = (row + quietZone) * moduleSize;
        modules.write(
          '<rect x="$x" y="$y" width="$moduleSize" height="$moduleSize"/>',
        );
      }
    }
    final svg =
        '''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $size $size" width="$size" height="$size" shape-rendering="crispEdges">
<rect width="100%" height="100%" fill="white"/>
<g fill="black">$modules</g>
</svg>
''';
    await path.writeAsString(svg, flush: true);
  }
}
