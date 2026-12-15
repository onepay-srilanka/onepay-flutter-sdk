import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

import 'onepay_api_exception.dart';

/// What the customer is paying for.
@immutable
class PaymentRequest {
  const PaymentRequest({
    required this.merchantName,
    required this.orderId,
    required this.amountMinor,
    required this.customer,
    this.currency = 'LKR',
    this.merchantInitials,
    this.sessionToken,
    this.checkoutHash,
  }) : assert(amountMinor > 0, 'amountMinor must be greater than zero'),
       assert(
         amountMinor <= maxAmountMinor,
         'amountMinor must be at most 9999999999 (99,999,999.99).',
       ),
       assert(
         amountMinor >=
             (currency == 'LKR' ? minAmountMinorLkr : minAmountMinor),
         'amountMinor is below the minimum: LKR 100.00 (10000), or 1.00 '
         '(100) in any other currency.',
       ),
       // Keep in step with [supportedCurrencies]; a const constructor cannot
       // call Set.contains.
       assert(
         currency == 'LKR' ||
             currency == 'USD' ||
             currency == 'AUD' ||
             currency == 'JPY' ||
             currency == 'EUR' ||
             currency == 'GBP' ||
             currency == 'SGD' ||
             currency == 'INR' ||
             currency == 'CAD' ||
             currency == 'CHF',
         'currency must be one of LKR, USD, AUD, JPY, EUR, GBP, SGD, INR, '
         'CAD, CHF.',
       ),
       assert(
         orderId.length >= minOrderIdLength &&
             orderId.length <= maxOrderIdLength,
         'orderId must be 10-21 characters.',
       );

  /// Builds a request from a decimal [amount] such as `2020.10`, converting it
  /// to [amountMinor] (`202010`) by rounding to the nearest minor unit.
  ///
  /// Use this when your price is already a `double`, so you don't hand-roll
  /// `price * 100` (which truncates to the wrong value, e.g.
  /// `(128.14 * 100).toInt() == 12813`). Prefer passing [amountMinor] directly when
  /// you store prices as integers.
  factory PaymentRequest.fromDouble({
    required String merchantName,
    required String orderId,
    required double amount,
    required CustomerInfo customer,
    String currency = 'LKR',
    String? merchantInitials,
    String? sessionToken,
    String? checkoutHash,
  }) {
    assert(amount.isFinite && amount > 0, 'amount must be a finite number > 0');
    return PaymentRequest(
      merchantName: merchantName,
      orderId: orderId,
      amountMinor: (amount * 100).round(),
      currency: currency,
      merchantInitials: merchantInitials,
      sessionToken: sessionToken,
      checkoutHash: checkoutHash,
      customer: customer,
    );
  }

  /// Shown as "Paying {merchantName}".
  final String merchantName;

  /// Currencies the checkout API accepts.
  static const supportedCurrencies = <String>{
    'LKR',
    'USD',
    'AUD',
    'JPY',
    'EUR',
    'GBP',
    'SGD',
    'INR',
    'CAD',
    'CHF',
  };

  /// Largest amount the checkout API accepts (10 digits, 2 decimals), in minor
  /// units: 99,999,999.99.
  static const maxAmountMinor = 9999999999;

  /// Smallest amount the checkout API accepts, in minor units: 100.00 for LKR
  /// and 1.00 for every other currency.
  static const minAmountMinorLkr = 10000;
  static const minAmountMinor = 100;

  /// Smallest amount the checkout API accepts for [currency], in minor units.
  static int minAmountMinorFor(String currency) =>
      currency == 'LKR' ? minAmountMinorLkr : minAmountMinor;

  /// Length limits of [orderId], which is sent to Onepay as `reference`.
  static const minOrderIdLength = 10;
  static const maxOrderIdLength = 21;

  /// Problems that would make the checkout API reject this request, worded like
  /// the API's own errors. Empty when the request is valid.
  ///
  /// The constructor asserts catch the amount, currency and `orderId` rules in
  /// debug builds (and at compile time for a `const` request). Asserts are
  /// removed from release builds, so this is the check that still runs there;
  /// [OnepayHttpClient.startTransaction] calls it before any network call.
  List<String> validate() => [
    ...validateFields(
      orderId: orderId,
      amountMinor: amountMinor,
      currency: currency,
    ),
    ...customer.validate(),
  ];

  /// What a [checkoutHash] must look like: a SHA-256 as hex.
  static final RegExp _sha256Hex = RegExp(r'^[0-9a-fA-F]{64}$');

  /// Problems with [checkoutHash]. Checked by [OnepayHttpClient] only: demos
  /// and tests with a fake client need no hash.
  List<String> validateHash() => [
    if (checkoutHash == null || checkoutHash!.isEmpty)
      'checkoutHash: This field is required. Create it on your server, see '
          'docs/merchant-hashes.md.'
    else if (!_sha256Hex.hasMatch(checkoutHash!))
      'checkoutHash: Must be a SHA-256 hash as 64 hex characters.',
  ];

  /// The amount, currency and `orderId` rules of [validate] for raw values.
  ///
  /// Exists because a [PaymentRequest] with these values wrong cannot be built
  /// in debug builds (the constructor asserts), which would leave the rules
  /// untestable.
  @visibleForTesting
  static List<String> validateFields({
    required String orderId,
    required int amountMinor,
    required String currency,
  }) {
    final problems = <String>[];

    if (!supportedCurrencies.contains(currency)) {
      problems.add(
        'currency: "$currency" is not supported. Use one of '
        '${supportedCurrencies.join(', ')}.',
      );
    } else if (amountMinor < minAmountMinorFor(currency)) {
      final min = minAmountMinorFor(currency) ~/ 100;
      problems.add('amount: For $currency, the minimum value is $min.');
    }
    if (amountMinor > maxAmountMinor) {
      problems.add('amount: The maximum value is 99,999,999.99.');
    }

    if (orderId.trim().isEmpty) {
      problems.add('orderId: This field may not be blank.');
    } else if (orderId.length < minOrderIdLength ||
        orderId.length > maxOrderIdLength) {
      problems.add(
        'orderId: Must be $minOrderIdLength-$maxOrderIdLength characters '
        '(got ${orderId.length}).',
      );
    }
    return problems;
  }

  /// Merchant order reference, shown under the merchant name. Must be 10-21
  /// characters.
  final String orderId;

  /// Amount in minor units: the decimal amount multiplied by 100.
  ///
  /// This is an integer, never a decimal. Pass `202010` for LKR 2,020.10, not
  /// `2020.10`:
  ///
  /// | Amount (LKR) | `amountMinor` |
  /// |--------------|---------------|
  /// | 2,020.10     | `202010`      |
  /// | 2,020.00     | `202000`      |
  /// | 100.50       | `10050`       |
  ///
  /// The plugin currently assumes a two-decimal currency (LKR). If you hold a
  /// decimal `double`, use [PaymentRequest.fromDouble].
  final int amountMinor;

  /// ISO 4217 currency code, one of [supportedCurrencies]. The minimum amount
  /// is LKR 100.00, or 1.00 in any other currency.
  final String currency;

  /// Two letters for the merchant avatar. Derived from [merchantName] if null.
  final String? merchantInitials;

  /// Opaque session created by the merchant backend for this payment.
  final String? sessionToken;

  /// Signature of this payment, made on **your server** with your hash salt:
  /// lowercase hex SHA-256 of `app_id + currency + amount (two decimals) +
  /// hash_salt`. Required by the Onepay backend; see
  /// `docs/merchant-hashes.md`. The salt itself never goes into the app.
  final String? checkoutHash;

  /// Customer details sent to Onepay when the checkout is created. Required by
  /// the checkout API.
  final CustomerInfo customer;

  /// [amountMinor] as a decimal amount (LKR 2,020.00 -> `2020.0`).
  double get amount => amountMinor / 100;

  String get initials {
    final given = merchantInitials;
    if (given != null && given.isNotEmpty) return given.toUpperCase();
    final letters =
        merchantName
            .split(RegExp(r'[^A-Za-z0-9]+'))
            .where((w) => w.isNotEmpty)
            .map((w) => w[0])
            .join();
    final two = letters.length >= 2 ? letters.substring(0, 2) : letters;
    return two.toUpperCase();
  }
}

/// Customer details for the create-checkout call.
@immutable
class CustomerInfo {
  const CustomerInfo({
    required this.firstName,
    required this.lastName,
    required this.phone,
    required this.email,
  });

  final String firstName;
  final String lastName;

  /// International format, e.g. `+94771234567`.
  final String phone;
  final String email;

  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Problems that would make the checkout API reject these details. Empty
  /// when valid.
  List<String> validate() => [
    if (firstName.trim().isEmpty)
      'customer.firstName: This field may not be blank.',
    if (lastName.trim().isEmpty)
      'customer.lastName: This field may not be blank.',
    if (phone.trim().isEmpty) 'customer.phone: This field may not be blank.',
    if (email.trim().isEmpty)
      'customer.email: This field may not be blank.'
    else if (!_email.hasMatch(email.trim()))
      'customer.email: Enter a valid email address.',
  ];
}

/// A checkout created on the Onepay backend.
@immutable
class CheckoutTransaction {
  const CheckoutTransaction({
    required this.ipgTransactionId,
    this.clientSecret = '',
    this.identityHash = '',
    this.sessionLifetime,
  });

  /// Identifies the payment on every later call.
  final String ipgTransactionId;

  /// Short-lived secret for this transaction only (`ocs_…`), sent as a bearer
  /// token on the payment calls. Never logged.
  final String clientSecret;

  /// The app identity hash the checkout was created for (opaque, never the
  /// package name). The client secret only works together with it.
  final String identityHash;

  /// How long the payment session lasts from the moment the checkout was
  /// created. Null when the backend did not say; the sheet then never ends
  /// the session itself.
  final Duration? sessionLifetime;

  @override
  String toString() =>
      'CheckoutTransaction(ipgTransactionId: $ipgTransactionId, '
      'clientSecret: <redacted>, identityHash: <redacted>, '
      'sessionLifetime: $sessionLifetime)';
}

/// One entry of the verify response's `provider_keys`.
@immutable
class ProviderKey {
  const ProviderKey({
    required this.id,
    required this.key,
    this.merchantIdentifier,
  });

  final int id;

  /// Provider name as the backend sends it, e.g. `MASTERCARD`, `Q-PLUS`.
  final String key;
  final String? merchantIdentifier;

  /// [key] upper-cased and trimmed, for matching.
  String get normalized => key.trim().toUpperCase();
}

/// Google Pay values for one checkout: Onepay's part from the backend
/// (`data.google_pay` of the verify call), the same values the web gateway
/// uses, plus the merchant's own Google merchant id from
/// `OnepayConfig.googlePayMerchantId`.
@immutable
class GooglePaySetup {
  const GooglePaySetup({
    required this.providerId,
    required this.gatewayMerchantId,
    required this.merchantName,
    this.gateway = 'mpgs',
    this.merchantId,
    this.production = false,
  });

  /// Id of the merchant's Google Pay provider assignment, sent back on the
  /// charge call. A string because the card service reads it as one.
  final String providerId;

  /// Tokenization gateway (`mpgs`).
  final String gateway;

  /// MPGS merchant id the Google Pay token is encrypted for.
  final String gatewayMerchantId;

  /// The merchant's Google merchant id (Google Pay & Wallet Console), from
  /// `OnepayConfig.googlePayMerchantId`; Google requires it in production.
  final String? merchantId;

  /// Shown in the Google Pay sheet.
  final String merchantName;

  /// Google Pay's PRODUCTION environment (live transactions) or TEST.
  final bool production;

  @override
  bool operator ==(Object other) =>
      other is GooglePaySetup &&
      other.providerId == providerId &&
      other.gateway == gateway &&
      other.gatewayMerchantId == gatewayMerchantId &&
      other.merchantId == merchantId &&
      other.merchantName == merchantName &&
      other.production == production;

  @override
  int get hashCode => Object.hash(
    providerId,
    gateway,
    gatewayMerchantId,
    merchantId,
    merchantName,
    production,
  );

  /// This setup with the merchant's Google merchant id.
  GooglePaySetup withMerchantId(String? merchantId) => GooglePaySetup(
    providerId: providerId,
    gateway: gateway,
    gatewayMerchantId: gatewayMerchantId,
    merchantId: merchantId,
    merchantName: merchantName,
    production: production,
  );

  /// Reads `data.google_pay`. Null when it is missing or incomplete, which
  /// hides Google Pay. The Google merchant id is not in it: the merchant sets
  /// it in `OnepayConfig.googlePayMerchantId`.
  static GooglePaySetup? fromJson(Object? json) {
    if (json is! Map<String, Object?>) return null;
    String? text(String key) => switch (json[key]) {
      final String s when s.trim().isNotEmpty => s.trim(),
      final int i => '$i',
      _ => null,
    };
    final providerId = text('provider_id');
    final mid = text('gateway_merchant_id');
    if (providerId == null || mid == null) return null;
    return GooglePaySetup(
      providerId: providerId,
      gateway: text('gateway') ?? 'mpgs',
      gatewayMerchantId: mid,
      merchantName: text('merchant_name') ?? 'Onepay',
      production: json['environment'] == 'PRODUCTION',
    );
  }
}

/// What the gateway offers for one checkout (response of the verify call).
@immutable
class PaymentOptions {
  const PaymentOptions({
    required this.providerKeys,
    this.transactionStatus,
    this.eligibleForDiscount = false,
    this.googlePay,
    this.raw = const {},
  });

  /// Providers the backend enabled for this merchant.
  final List<ProviderKey> providerKeys;

  /// `transaction_status` of the checkout, e.g. `KOKO_APPROVED`.
  final String? transactionStatus;

  /// `is_eligible_for_discount`: the customer may pay with a bank card discount.
  final bool eligibleForDiscount;

  /// Google Pay values from the backend; null when the merchant cannot take
  /// Google Pay for this transaction.
  final GooglePaySetup? googlePay;

  /// The decoded response without the merchant secrets it carries.
  final Map<String, Object?> raw;

  /// Parses the verify response. Throws [OnepayApiException] when
  /// `data.provider_keys` is missing or malformed.
  factory PaymentOptions.fromVerifyResponse(Map<String, Object?> json) {
    const invalid = OnepayApiException(
      OnepayApiErrorKind.invalid,
      'Verify response had no data.provider_keys.',
    );
    final data = json['data'];
    if (data is! Map<String, Object?>) throw invalid;
    final list = data['provider_keys'];
    if (list is! List<Object?>) throw invalid;

    final keys = <ProviderKey>[];
    for (final item in list) {
      if (item is! Map<String, Object?>) continue;
      final key = item['key'];
      if (key is! String || key.trim().isEmpty) continue;
      final id = item['id'];
      final identifier = item['merchant_identifier'];
      keys.add(
        ProviderKey(
          id: id is int ? id : 0,
          key: key,
          merchantIdentifier: identifier is String ? identifier : null,
        ),
      );
    }

    // The SDK's verify call sends no merchant secrets. Should an app token or
    // hash salt ever appear, it is not kept.
    final app = data['app'];
    final cleaned = <String, Object?>{
      ...json,
      'data': {
        ...data,
        if (app is Map<String, Object?>)
          'app': {...app}
            ..removeWhere((k, _) => k == 'app_token' || k == 'hash_salt'),
      },
    };

    final status = data['transaction_status'];
    return PaymentOptions(
      providerKeys: keys,
      transactionStatus: status is String ? status : null,
      eligibleForDiscount: data['is_eligible_for_discount'] == true,
      googlePay: GooglePaySetup.fromJson(data['google_pay']),
      raw: cleaned,
    );
  }
}

/// A wallet shown as a tile on the methods screen.
@immutable
class WalletProvider {
  const WalletProvider({
    required this.id,
    required this.name,
    required this.mark,
    required this.background,
    required this.foreground,
    this.logoAsset,
    this.logoPackage,
    this.appLink,
    String? providerKey,
  }) : _providerKey = providerKey;

  final String id;
  final String name;

  final String? _providerKey;

  /// Name of this wallet in the verify response's `provider_keys`
  /// (case-insensitive). Defaults to the upper-cased [id].
  String get providerKey => _providerKey ?? id.toUpperCase();

  /// Single letter shown when [logoAsset] is not set.
  final String mark;
  final Color background;
  final Color foreground;

  /// Asset path of the real wallet logo (28 px well).
  final String? logoAsset;

  /// Package that owns [logoAsset]; null when it lives in the host app.
  final String? logoPackage;

  /// Deep link used by "Open {wallet}" on the waiting screen.
  final Uri? appLink;

  static const frimi = WalletProvider(
    id: 'frimi',
    name: 'FriMi',
    mark: 'F',
    background: Color(0xFFF45A1C),
    foreground: Color(0xFFFFFFFF),
    logoAsset: 'assets/images/wallets/frimi.png',
    logoPackage: 'onepay_ipg',
  );
  static const qplus = WalletProvider(
    id: 'qplus',
    name: 'Qplus',
    mark: 'Q',
    background: Color(0xFF1B2A6B),
    foreground: Color(0xFFFFFFFF),
    logoAsset: 'assets/images/wallets/qplus.png',
    logoPackage: 'onepay_ipg',
    providerKey: 'Q-PLUS',
  );

  /// Background matches the HelaPay logo's blue (#0076FE).
  static const helapay = WalletProvider(
    id: 'helapay',
    name: 'HelaPay',
    mark: 'H',
    background: Color(0xFF0076FE),
    foreground: Color(0xFFFFFFFF),
    logoAsset: 'assets/images/wallets/helapay.jpeg',
    logoPackage: 'onepay_ipg',
  );

  static const defaults = [frimi, qplus, helapay];
}

/// Card details collected by the sheet. Never log or persist this object.
@immutable
class CardDetails {
  const CardDetails({
    required this.number,
    required this.expiryMonth,
    required this.expiryYear,
    required this.cvv,
    this.holderName,
  });

  final String number;
  final int expiryMonth;
  final int expiryYear;
  final String cvv;
  final String? holderName;

  String get last4 =>
      number.length >= 4 ? number.substring(number.length - 4) : number;

  @override
  String toString() => 'CardDetails(••••$last4)';
}

/// Proof of a completed payment.
@immutable
class PaymentReceipt {
  const PaymentReceipt({
    required this.reference,
    required this.paidAt,
    required this.paidWith,
    required this.orderId,
    required this.amountMinor,
    required this.currency,
    this.discountMinor = 0,
  });

  /// Onepay's id of the payment (`ipg_transaction_id`).
  final String reference;
  final DateTime paidAt;

  /// e.g. "VISA ending 4242", "Google Pay", "FriMi wallet".
  final String paidWith;
  final String orderId;

  /// What the customer paid, after any card discount.
  final int amountMinor;
  final String currency;

  /// What a card discount took off; 0 without one.
  final int discountMinor;

  /// The price before the discount.
  int get amountBeforeDiscountMinor => amountMinor + discountMinor;
}

/// Final outcome returned to the host app by `OnepayIpg.pay`.
sealed class PaymentResult {
  const PaymentResult();
}

final class PaymentSuccess extends PaymentResult {
  const PaymentSuccess(this.receipt);
  final PaymentReceipt receipt;

  /// The payment reference, same as [PaymentReceipt.reference].
  String get reference => receipt.reference;
}

/// The customer saw a failure (decline, timeout, error) and closed the sheet.
final class PaymentFailure extends PaymentResult {
  const PaymentFailure({required this.title, required this.message, this.code});

  /// What the sheet told the customer.
  final String title;
  final String message;

  /// The SDK's own category of the failure, e.g. `rejected_by_bank`.
  final String? code;
}

/// The customer closed the sheet before paying.
final class PaymentCancelled extends PaymentResult {
  const PaymentCancelled();
}
