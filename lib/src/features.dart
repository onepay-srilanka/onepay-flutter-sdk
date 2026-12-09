/// Payment methods that are built but not released yet. Not exported: a
/// release turns a feature on here.
abstract final class OnepayFeatures {
  /// Google Pay, off until Google approves it for production. While off, a
  /// `GPAY-*` provider from the backend and `OnepayConfig.googlePay` are
  /// ignored: no button, no device check, no charge.
  ///
  /// Tests turn it on to cover the Google Pay flow.
  static bool googlePay = false;
}
