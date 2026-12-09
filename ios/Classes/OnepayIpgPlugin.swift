import Flutter
import UIKit

/// iOS host for the Onepay IPG plugin.
///
/// The sheet, card form, wallets and 3-D Secure page are rendered in Dart.
/// Apple Pay (PassKit) is not enabled yet: the native wallet reports
/// `unavailable`, so the Dart side hides the native wallet button on iOS.
public class OnepayIpgPlugin: NSObject, FlutterPlugin, OnepayIpgHostApi {
  public static func register(with registrar: FlutterPluginRegistrar) {
    let instance = OnepayIpgPlugin()
    OnepayIpgHostApiSetup.setUp(binaryMessenger: registrar.messenger(), api: instance)
  }

  func isNativeWalletReady(
    environment: NativeWalletEnvironment,
    isReadyToPayRequestJson: String,
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    completion(.success(false))
  }

  func requestNativeWallet(
    environment: NativeWalletEnvironment,
    paymentDataRequestJson: String,
    completion: @escaping (Result<NativeWalletResult, Error>) -> Void
  ) {
    completion(.success(NativeWalletResult(
      status: .unavailable,
      paymentDataJson: nil,
      errorMessage: "Apple Pay is not enabled in this version"
    )))
  }
}
