import 'package:flutter/foundation.dart';

import 'discount.dart';
import 'models.dart';
import 'onepay_api_exception.dart';

/// A page the bank (or wallet provider) renders for the customer, such as a
/// 3-D Secure challenge. Onepay shows it edge to edge inside the sheet.
@immutable
class HostedChallenge {
  const HostedChallenge({
    required this.sessionId,
    required this.returnUrl,
    this.url,
    this.html,
    this.displayHost,
  }) : assert(url != null || html != null, 'Provide a url or html');

  /// Identifies the charge so [OnepayClient.completeHostedChallenge] can
  /// resolve it.
  final String sessionId;

  /// Navigation to a URL starting with this value ends the challenge.
  final Uri returnUrl;

  /// Page to load. Must be https in production.
  final Uri? url;

  /// Inline page, used by the fake client and tests.
  final String? html;

  /// Host shown on the right of the banner. Defaults to `url.host`.
  final String? displayHost;
}

/// Result of submitting a card.
sealed class CardChargeResult {
  const CardChargeResult();
}

final class ChallengeRequired extends CardChargeResult {
  const ChallengeRequired(this.challenge);
  final HostedChallenge challenge;
}

/// The card service accepted the payment (or finished it without 3-D Secure)
/// and the result has to be fetched with [OnepayClient.awaitPaymentResult].
final class ChargePending extends CardChargeResult {
  const ChargePending();
}

final class ChargeFinished extends CardChargeResult {
  const ChargeFinished(this.outcome);
  final PaymentOutcome outcome;
}

/// Terminal result of a charge.
sealed class PaymentOutcome {
  const PaymentOutcome();
}

final class Paid extends PaymentOutcome {
  const Paid(this.receipt);
  final PaymentReceipt receipt;
}

final class Declined extends PaymentOutcome {
  const Declined({required this.title, required this.message, this.code});

  /// [code] of a decline that no other card can fix: the merchant has no
  /// card gateway. The sheet then offers other payment options.
  static const String merchantUnavailableCode = 'merchant_unavailable';

  /// The card service answered with an error instead of a payment result.
  static const String gatewayErrorCode = 'gateway_error';

  final String title;
  final String message;
  final String? code;
}

/// The result could not be confirmed in time. The payment may still complete,
/// so the customer must not be invited to pay again.
final class Unconfirmed extends PaymentOutcome {
  const Unconfirmed();
}

/// Answer to [OnepayClient.requestWalletPayment].
sealed class WalletRequestResult {
  const WalletRequestResult();
}

/// The request is on its way to the wallet app, or may be: when it is not
/// certain, waiting for the result is safer than sending a second request.
final class WalletRequestSent extends WalletRequestResult {
  const WalletRequestSent();
}

/// Nothing was sent to the wallet app. Shown on the phone number screen, where
/// the customer can correct the number or go back.
final class WalletRequestRejected extends WalletRequestResult {
  const WalletRequestRejected({required this.title, required this.message});
  final String title;
  final String message;
}

/// Backend contract used by the sheet. Implement it against the Onepay API;
/// [FakeOnepayClient] reproduces the canvas prototype for demos and tests.
///
/// Implementations must throw nothing for business outcomes (declines are
/// returned as [Declined]); thrown errors are shown as a generic failure.
abstract interface class OnepayClient {
  /// Checks [request], creates the checkout and returns its transaction,
  /// with the client secret of the payment session.
  /// Throws [OnepayApiException] when the request is invalid, or on transport
  /// or protocol failures.
  Future<CheckoutTransaction> startTransaction({
    required PaymentRequest request,
  });

  /// Asks the gateway which payment options apply to [transaction].
  /// Throws [OnepayApiException] on transport or protocol failures.
  Future<PaymentOptions> fetchPaymentOptions({
    required CheckoutTransaction transaction,
  });

  /// Lists the bank card discounts [transaction] is eligible for. Called only
  /// when [PaymentOptions.eligibleForDiscount] is true.
  /// Throws [OnepayApiException] on transport or protocol failures.
  Future<List<CardDiscount>> fetchDiscounts({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  });

  /// Applies one discount and returns the new total. A transaction holds one
  /// discount at a time; the sheet resets the current one before another.
  /// Throws [OnepayApiException] when it was not (or may not have been)
  /// applied.
  Future<AppliedDiscount> applyDiscount({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required CardDiscount discount,
  });

  /// Removes the applied discount and returns the full total in minor units.
  /// Throws [OnepayApiException] when the removal was not confirmed.
  Future<int> resetDiscount({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  });

  /// Asks the card provider (PAYCORP) for its hosted card page. The sheet
  /// shows the returned challenge in a web view, like a bank page.
  /// Throws [OnepayApiException] on transport or protocol failures.
  Future<HostedChallenge> requestHostedCardPage({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  });

  /// Submits card details. Returns a [ChallengeRequired] when the bank needs
  /// the customer to authenticate on its hosted page.
  Future<CardChargeResult> chargeCard({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required int providerId,
    required CardDetails card,
    required bool saveCard,
  });

  /// Asks the backend once where the transaction stands. Returns the final
  /// outcome, or `null` while it is still pending. Throws
  /// [OnepayApiException] when the answer cannot be fetched.
  Future<PaymentOutcome?> checkPaymentResult({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required String paidWith,
  });

  /// Waits for the final result of the transaction (after a [ChargePending]),
  /// asking the backend until it is final. Returns [Declined] for a failed
  /// payment and [Unconfirmed] when it is still pending after the wait;
  /// throws [OnepayApiException] when the result cannot be fetched.
  Future<PaymentOutcome> awaitPaymentResult({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required String paidWith,
  });

  /// Called when the hosted page navigates to its return URL. The returned
  /// address is only a signal: implementations must not trust its query
  /// parameters and confirm the result with the backend.
  Future<PaymentOutcome> completeHostedChallenge({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required HostedChallenge challenge,
    required Uri returnedUri,
    required String paidWith,
  });

  /// Charges the Google Pay [paymentDataJson] (Google's `PaymentData`) through
  /// the merchant's Google Pay provider in [setup]. Like [chargeCard], the bank
  /// may first ask for 3-D Secure ([ChallengeRequired]); [ChargePending] means
  /// the result is fetched with [awaitPaymentResult].
  Future<CardChargeResult> chargeGooglePay({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required GooglePaySetup setup,
    required String paymentDataJson,
    required String paidWith,
  });

  /// Sends an approval request to the customer's wallet app. [phoneNational]
  /// is the number without `+94` or a leading zero, e.g. `771234567`.
  Future<WalletRequestResult> requestWalletPayment({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required WalletProvider wallet,
    required String phoneNational,
  });

  /// Resolves when the customer approves or declines in the wallet app, or
  /// with [Unconfirmed] when there is no answer within [timeout].
  Future<PaymentOutcome> awaitWalletApproval({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required WalletProvider wallet,
    required String paidWith,
    required Duration timeout,
  });
}
