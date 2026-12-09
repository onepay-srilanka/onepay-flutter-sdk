import 'models.dart';
import 'onepay_api_exception.dart';
import 'onepay_client.dart';

/// What the customer reads when a wallet payment goes wrong. Card wording
/// ("your bank", "check your card") never fits here: the customer acts in the
/// wallet app.
abstract final class WalletMessages {
  /// Failure code when the customer (or the wallet) refused the payment.
  static const String failedCode = 'wallet_failed';

  /// Failure code when the wallet itself reported that the request expired.
  static const String timedOutCode = 'wallet_timed_out';

  // ---- On the phone number screen --------------------------------------------
  static WalletRequestRejected checkNumber(WalletProvider w) =>
      WalletRequestRejected(
        title: 'Check your mobile number',
        message:
            "We couldn't send the request to this number. Enter the mobile "
            'number registered with ${w.name}.',
      );

  static WalletRequestRejected notRegistered(WalletProvider w) =>
      WalletRequestRejected(
        title: 'Number not active on ${w.name}',
        message:
            'Use a number registered with ${w.name}, or go back and choose '
            'another way to pay.',
      );

  static WalletRequestRejected serviceDown(WalletProvider w) =>
      WalletRequestRejected(
        title: '${w.name} is unavailable right now',
        message:
            'Please try again in a moment, or go back and choose another way '
            'to pay.',
      );

  /// Another try cannot help: the wallet is not set up here or does not know
  /// the payment.
  static WalletRequestRejected notAvailable(WalletProvider w) =>
      WalletRequestRejected(
        title: "${w.name} can't be used here",
        message:
            "This payment can't be made with ${w.name}. Go back and choose "
            'another way to pay.',
      );

  /// For a request that ended in an exception.
  static WalletRequestRejected forError(Object e, WalletProvider w) =>
      switch (e is OnepayApiException ? e.kind : null) {
        OnepayApiErrorKind.network => const WalletRequestRejected(
          title: 'No connection',
          message: 'Check your internet connection and try again.',
        ),
        OnepayApiErrorKind.unauthorized ||
        OnepayApiErrorKind.configuration => notAvailable(w),
        _ => serviceDown(w),
      };

  // ---- On the failed screen ----------------------------------------------------
  static Declined failed(WalletProvider w) => Declined(
    title: '${w.name} payment not completed',
    message:
        "The request was declined, or ${w.name} couldn't complete it. Check "
        'your balance and limits in the ${w.name} app before you try again.',
    code: failedCode,
  );

  static Declined timedOut(WalletProvider w) => Declined(
    title: '${w.name} request timed out',
    message:
        "${w.name} didn't complete the request in time. If it is still showing "
        'in the app, please decline it.',
    code: timedOutCode,
  );

  /// The time to approve ran out, or the result could not be read. The request
  /// may still be open in the app, so this never says no money was taken.
  static String unconfirmedTitle(WalletProvider w) =>
      'No answer from ${w.name} yet';

  static String unconfirmedMessage(WalletProvider w) =>
      'If the request is still open in the ${w.name} app, please decline it. '
      'If you already approved it, do not pay again: check with the merchant '
      'first.';
}
