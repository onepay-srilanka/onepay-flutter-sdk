// Pigeon schema for the native bridge. Regenerate with:
//   dart run pigeon --input pigeons/onepay_ipg.dart
// ignore_for_file: one_member_abstracts
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/platform/messages.g.dart',
    dartOptions: DartOptions(),
    kotlinOut: 'android/src/main/kotlin/lk/onepay/onepay_ipg/Messages.g.kt',
    kotlinOptions: KotlinOptions(package: 'lk.onepay.onepay_ipg'),
    swiftOut: 'ios/Classes/Messages.g.swift',
    dartPackageName: 'onepay_ipg',
  ),
)

/// Google Pay environment.
enum NativeWalletEnvironment { test, production }

/// Outcome of a native wallet (Google Pay / Apple Pay) request.
enum NativeWalletStatus { success, cancelled, unavailable, error }

class NativeWalletResult {
  NativeWalletResult({
    required this.status,
    this.paymentDataJson,
    this.errorMessage,
  });

  NativeWalletStatus status;

  /// Raw Google Pay `PaymentData` JSON when [status] is success.
  String? paymentDataJson;

  String? errorMessage;
}

@HostApi()
abstract class OnepayIpgHostApi {
  /// Whether the device can pay with Google Pay (Android) or Apple Pay (iOS).
  @async
  bool isNativeWalletReady(
    NativeWalletEnvironment environment,
    String isReadyToPayRequestJson,
  );

  /// Shows the native wallet payment sheet and returns the payment token.
  @async
  NativeWalletResult requestNativeWallet(
    NativeWalletEnvironment environment,
    String paymentDataRequestJson,
  );
}
