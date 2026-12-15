import 'dart:async';

import 'discount.dart';
import 'models.dart';
import 'onepay_api_exception.dart';
import 'onepay_client.dart';
import 'wallet_messages.dart';

/// In-memory client that reproduces the canvas prototype: card goes through a
/// mock bank page, wallets wait for "approval", everything ends in
/// [outcomeSuccess] or a decline. For demos, widget tests and goldens only.
class FakeOnepayClient implements OnepayClient {
  FakeOnepayClient({
    this.outcomeSuccess = true,
    this.processingDelay = const Duration(milliseconds: 2200),
    this.walletApprovalDelay = const Duration(seconds: 5),
    this.networkDelay = const Duration(milliseconds: 300),
    this.loadDelay = Duration.zero,
    this.failLoad = false,
    this.hostedPageDelay,
    this.hostedPageError,
    this.chargePending = false,
    this.providerKeys = defaultProviderKeys,
    this.cardDiscounts = false,
    this.discountsDelay,
    this.discountsError,
    this.applyDiscountError,
    this.resetDiscountError,
    this.sessionLifetime,
  });

  /// How long each payment session lasts. Null (the default) never ends it.
  /// Set it to a few minutes to see the session-ending warning.
  Duration? sessionLifetime;

  /// When true the payment is eligible for the sample bank card discounts.
  bool cardDiscounts;

  /// Time [fetchDiscounts] takes; defaults to [networkDelay].
  final Duration? discountsDelay;

  /// When set, the matching discount call fails with it after the delay.
  OnepayApiException? discountsError;
  OnepayApiException? applyDiscountError;
  OnepayApiException? resetDiscountError;

  /// Discount calls made, in order: `list`, `apply <id>`, `reset`.
  final List<String> discountCalls = [];

  /// What the verify call reports. Includes `KOKOPAY`, which the plugin
  /// ignores. Use `PAYCORP` instead of `MASTERCARD` for the hosted card flow.
  final List<String> providerKeys;

  static const defaultProviderKeys = [
    'MASTERCARD',
    'FRIMI',
    'HELAPAY',
    'Q-PLUS',
    'KOKOPAY',
    'GPAY-LKR',
  ];

  /// Time the create + verify calls take. Raise it to see the loading state.
  final Duration loadDelay;

  /// Time [requestHostedCardPage] takes; defaults to [networkDelay]. Raise it
  /// to see the "taking longer than usual" state.
  final Duration? hostedPageDelay;

  /// When set, [requestHostedCardPage] fails with it after the delay.
  OnepayApiException? hostedPageError;

  /// When true, [chargeCard] reports the payment as accepted with the result
  /// to follow, instead of showing the bank page.
  bool chargePending;

  /// What [requestWalletPayment] answers; [walletRequestError] is thrown
  /// instead when set.
  WalletRequestResult walletRequestResult = const WalletRequestSent();
  OnepayApiException? walletRequestError;

  /// When true, [startTransaction] fails with a network error.
  bool failLoad;

  /// When false every payment ends declined.
  bool outcomeSuccess;
  final Duration processingDelay;
  final Duration walletApprovalDelay;
  final Duration networkDelay;

  static final Uri _return = Uri.parse('onepay-fake://return');

  PaymentOutcome _outcome(PaymentRequest r, String paidWith) {
    if (!outcomeSuccess) {
      return const Declined(
        title: 'Your bank declined this card',
        message:
            'No money was taken. The card may have a limit or online '
            'payments turned off. You can start a new payment from the merchant.',
        code: 'declined',
      );
    }
    return Paid(
      PaymentReceipt(
        reference: 'OP-7K2M-91D',
        paidAt: DateTime.now(),
        paidWith: paidWith,
        orderId: r.orderId,
        amountMinor: r.amountMinor,
        currency: r.currency,
      ),
    );
  }

  @override
  Future<CheckoutTransaction> startTransaction({
    required PaymentRequest request,
  }) async {
    _discountedMinor = null;
    if (loadDelay > Duration.zero) await Future<void>.delayed(loadDelay);
    if (failLoad) {
      throw const OnepayApiException(
        OnepayApiErrorKind.network,
        'Fake network failure.',
      );
    }
    return CheckoutTransaction(
      ipgTransactionId: 'FAKE-IPG-TXN',
      clientSecret: 'ocs_fake',
      identityHash: 'fake-identity-hash',
      sessionLifetime: sessionLifetime,
    );
  }

  @override
  Future<PaymentOptions> fetchPaymentOptions({
    required CheckoutTransaction transaction,
  }) async => PaymentOptions(
    providerKeys: [
      for (var i = 0; i < providerKeys.length; i++)
        ProviderKey(id: i + 1, key: providerKeys[i]),
    ],
    transactionStatus: 'PENDING',
    eligibleForDiscount: cardDiscounts,
    googlePay:
        providerKeys.any((k) => k.toUpperCase().startsWith('GPAY'))
            ? googlePaySetup
            : null,
  );

  /// The total the made-up bank page asks for while a discount is applied.
  int? _discountedMinor;

  /// Made-up banks and offers.
  static List<CardDiscount> _sampleDiscounts(int amountMinor) => [
    for (final (i, (id, bank, method, type, percent, bins))
        in const [
          ('sample', 'Sample Bank', 'VISA', 'CREDIT', 15, ['424242', '411111']),
          (
            'harbour',
            'Harbour Bank',
            'MASTERCARD',
            'CREDIT',
            10,
            ['52345678', '555555'],
          ),
          ('hill', 'Hill Country Bank', 'AMEX', 'CREDIT', 10, ['378282']),
          ('lagoon', 'Lagoon Bank', 'VISA', 'DEBIT', 5, ['400005']),
        ].indexed)
      CardDiscount(
        discountId: id,
        bankId: i,
        bankName: bank,
        percentage: percent,
        amountBeforeMinor: amountMinor,
        amountAfterMinor: (amountMinor * (100 - percent) / 100).round(),
        bins: bins,
        cardType: type,
        paymentMethod: method,
      ),
  ];

  @override
  Future<List<CardDiscount>> fetchDiscounts({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  }) async {
    discountCalls.add('list');
    await Future<void>.delayed(discountsDelay ?? networkDelay);
    final error = discountsError;
    if (error != null) throw error;
    return _sampleDiscounts(request.amountMinor);
  }

  @override
  Future<AppliedDiscount> applyDiscount({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required CardDiscount discount,
  }) async {
    discountCalls.add('apply ${discount.discountId}');
    await Future<void>.delayed(networkDelay);
    final error = applyDiscountError;
    if (error != null) throw error;
    _discountedMinor = discount.amountAfterMinor;
    return AppliedDiscount(
      discountId: discount.discountId,
      totalPayableMinor: discount.amountAfterMinor,
      discountMinor: discount.amountBeforeMinor - discount.amountAfterMinor,
      percentage: discount.percentage,
      bins: discount.bins,
    );
  }

  @override
  Future<int> resetDiscount({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  }) async {
    discountCalls.add('reset');
    await Future<void>.delayed(networkDelay);
    final error = resetDiscountError;
    if (error != null) throw error;
    _discountedMinor = null;
    return request.amountMinor;
  }

  @override
  Future<HostedChallenge> requestHostedCardPage({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  }) async {
    await Future<void>.delayed(hostedPageDelay ?? networkDelay);
    final error = hostedPageError;
    if (error != null) throw error;
    return HostedChallenge(
      sessionId: 'fake-session',
      returnUrl: _return,
      displayHost: 'paycorp.example',
      html: _bankHtml(request),
    );
  }

  @override
  Future<CardChargeResult> chargeCard({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required int providerId,
    required CardDetails card,
    required bool saveCard,
  }) async {
    await Future<void>.delayed(networkDelay);
    if (chargePending) return const ChargePending();
    return ChallengeRequired(
      HostedChallenge(
        sessionId: 'fake-session',
        returnUrl: _return,
        displayHost: 'acs.samplebank.lk',
        html: _bankHtml(request),
      ),
    );
  }

  /// Answers for [checkPaymentResult], one per call; `null` means pending.
  /// Once empty it answers pending.
  final List<PaymentOutcome?> statusChecks = [];

  @override
  Future<PaymentOutcome?> checkPaymentResult({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required String paidWith,
  }) async {
    if (statusChecks.isEmpty) return null;
    return statusChecks.removeAt(0);
  }

  @override
  Future<PaymentOutcome> awaitPaymentResult({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required String paidWith,
  }) async {
    await Future<void>.delayed(processingDelay);
    return _outcome(request, paidWith);
  }

  @override
  Future<PaymentOutcome> completeHostedChallenge({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required HostedChallenge challenge,
    required Uri returnedUri,
    required String paidWith,
  }) async {
    await Future<void>.delayed(processingDelay);
    final approved = returnedUri.queryParameters['status'] != 'cancelled';
    if (!approved) {
      return const Declined(
        title: 'Payment not approved',
        message: 'You cancelled on your bank’s page. No money was taken.',
        code: 'cancelled',
      );
    }
    return _outcome(request, paidWith);
  }

  /// When true, [chargeGooglePay] asks for 3-D Secure first.
  bool googlePayChallenge = false;

  /// What the verify call reports for Google Pay when a `GPAY` key is set.
  GooglePaySetup googlePaySetup = sampleGooglePay;

  /// The default [googlePaySetup]: Google's TEST environment.
  static const sampleGooglePay = GooglePaySetup(
    providerId: '6',
    gatewayMerchantId: 'TESTONEPAYLKR',
    merchantName: 'Demo Shop',
  );

  @override
  Future<CardChargeResult> chargeGooglePay({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required GooglePaySetup setup,
    required String paymentDataJson,
    required String paidWith,
  }) async {
    await Future<void>.delayed(processingDelay);
    if (googlePayChallenge) {
      return ChallengeRequired(
        HostedChallenge(
          sessionId: 'fake-session',
          returnUrl: _return,
          displayHost: 'acs.samplebank.lk',
          html: _bankHtml(request),
        ),
      );
    }
    return ChargeFinished(_outcome(request, paidWith));
  }

  @override
  Future<WalletRequestResult> requestWalletPayment({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required WalletProvider wallet,
    required String phoneNational,
  }) async {
    await Future<void>.delayed(networkDelay);
    final error = walletRequestError;
    if (error != null) throw error;
    return walletRequestResult;
  }

  @override
  Future<PaymentOutcome> awaitWalletApproval({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required WalletProvider wallet,
    required String paidWith,
    required Duration timeout,
  }) async {
    if (walletApprovalDelay > timeout) {
      await Future<void>.delayed(timeout);
      return const Unconfirmed();
    }
    await Future<void>.delayed(walletApprovalDelay);
    return outcomeSuccess
        ? _outcome(request, paidWith)
        : WalletMessages.failed(wallet);
  }

  String _bankHtml(PaymentRequest r) {
    final amount = ((_discountedMinor ?? r.amountMinor) / 100).toStringAsFixed(
      2,
    );
    return '''
<!doctype html><html><head><meta name="viewport" content="width=device-width, initial-scale=1">
<style>body{margin:0;padding:24px;font-family:Arial,sans-serif;color:#222;background:#F1F5F2}
h1{font-size:18px;margin:0 0 14px}p{font-size:13px;line-height:1.45;color:#444;margin:0 0 14px}
label{display:block;font-size:12px;color:#444}input{display:block;box-sizing:border-box;width:100%;height:46px;margin:6px 0 14px;border:1px solid #BBB;border-radius:4px;padding:0 12px;font-size:16px}
a{display:block;box-sizing:border-box;text-align:center;line-height:46px;height:46px;border-radius:4px;text-decoration:none;font-size:15px;font-weight:700}
.go{background:#1D3B8B;color:#fff}.no{color:#1D3B8B;text-decoration:underline;font-weight:400;font-size:14px;margin-top:6px}</style></head>
<body><h1>Sample Bank secure checkout</h1>
<p>A one-time password was sent to the mobile number ending 4471. Enter it to approve ${r.currency} $amount to ${r.merchantName}.</p>
<label>One-time password<input inputmode="numeric" placeholder="6 digits"></label>
<a class="go" href="onepay-fake://return?status=approved">Confirm</a>
<a class="no" href="onepay-fake://return?status=cancelled">Cancel</a></body></html>''';
  }
}
