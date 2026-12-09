import 'dart:io';

import 'package:flutter/services.dart';

/// flutter_test renders every font as the square "Ahem" glyphs, which makes
/// text far wider than on a device and causes false overflow errors. Load the
/// real bundled Hanken Grotesk under the package-qualified family name the SDK
/// uses, so layout metrics match what ships.
Future<void> loadTestFonts() async {
  final file = File('assets/fonts/HankenGrotesk-Variable.ttf');
  if (!file.existsSync()) return;
  final loader = FontLoader('packages/onepay_ipg/HankenGrotesk')
    ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
  await loader.load();
}
