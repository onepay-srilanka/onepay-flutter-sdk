import 'dart:ui' as ui;

/// Browser details the card service needs for 3-D Secure, filled from the
/// device (the sheet is not a browser, so the values describe the device).
Map<String, Object?> buildDeviceDetails({
  ui.PlatformDispatcher? dispatcher,
  DateTime? now,
}) {
  final d = dispatcher ?? ui.PlatformDispatcher.instance;
  final view = d.views.isEmpty ? null : d.views.first;
  final size =
      view == null ? ui.Size.zero : view.physicalSize / view.devicePixelRatio;
  final locale = d.locale;
  final language =
      locale.countryCode == null || locale.countryCode!.isEmpty
          ? locale.languageCode
          : '${locale.languageCode}-${locale.countryCode}';
  return {
    'browser': 'MOZILLA/4.0',
    'browserDetails': {
      'javaEnabled': false,
      'javaScriptEnabled': true,
      'language': language,
      'screenHeight': size.height.round() > 0 ? size.height.round() : 864,
      'screenWidth': size.width.round() > 0 ? size.width.round() : 1536,
      // Minutes the device is ahead of UTC (Sri Lanka: 330).
      'timeZone': (now ?? DateTime.now()).timeZoneOffset.inMinutes,
      'colorDepth': 24,
      '3DSecureChallengeWindowSize': 'FULL_SCREEN',
    },
  };
}
