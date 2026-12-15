import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'card_encryption.dart';
import 'card_route.dart';
import 'device_details.dart';
import 'discount.dart';
import 'models.dart';
import 'onepay_api_exception.dart';
import 'onepay_client.dart';
import 'onepay_environment.dart';
import 'transaction_status.dart';
import 'wallet_messages.dart';

/// [OnepayClient] backed by the Onepay REST API.
///
/// Creates the checkout for the app's registered identity (the merchant's
/// identity hash of the Android package name / iOS bundle id, never the name
/// itself), which returns a short-lived client secret for that one
/// transaction. With it, this client asks the gateway which payment
/// options apply, requests the hosted card page, charges a card or a Google
/// Pay token, starts FriMi and Qplus wallet payments, and fetches the
/// transaction result.
///
/// Credentials, request bodies and responses are never logged.
class OnepayHttpClient implements OnepayClient {
  OnepayHttpClient({
    required this.environment,
    required this.appId,
    required this.appToken,
    required this.identityHash,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 20),
    this.debugLogs = kDebugMode,
    this.resultWait = const Duration(seconds: 60),
    this.pollInterval = defaultPollInterval,
    @visibleForTesting this.sdkBaseUrlOverride,
  }) : _http = httpClient ?? http.Client();

  final OnepayEnvironment environment;

  /// Merchant app id.
  final String appId;

  /// Merchant app token (`Authorization` header) of the create-checkout and
  /// status calls.
  final String appToken;

  /// The merchant's identity hash of this app (see
  /// `OnepayConfig.identityHash`), sent instead of the package name / bundle
  /// id. Made on the merchant's server; the hash salt is never in the app.
  final String identityHash;

  /// Replaces [OnepayEnvironment.sdkBaseUrl], for tests.
  @visibleForTesting
  final String? sdkBaseUrlOverride;

  /// [path] under the SDK service.
  Uri _sdkUri(String path) => switch (sdkBaseUrlOverride) {
    final String base => Uri.parse('$base$path'),
    null => environment.sdkUri(path),
  };

  /// Per-request timeout.
  final Duration timeout;

  /// Prints each request and response with `debugPrint`. On by default in
  /// debug builds only. The credential headers are redacted and
  /// the customer's phone and email are masked.
  final bool debugLogs;

  /// How long [awaitPaymentResult] keeps asking before it gives up with
  /// [Unconfirmed].
  final Duration resultWait;

  /// Pause before the next status check, given how many checks were made.
  final Duration Function(int checks) pollInterval;

  /// 2 s for the first checks, then 5 s. The status endpoint allows 120
  /// requests a minute per merchant app.
  static Duration defaultPollInterval(int checks) =>
      Duration(seconds: checks < 5 ? 2 : 5);

  /// Failed status checks in a row (network, timeout, server) that
  /// [awaitPaymentResult] tolerates before it gives up.
  static const int maxStatusFailures = 4;

  final http.Client _http;

  /// The redirect target for mobile apps; the SDK never navigates to it. The
  /// hosted card page returns to it.
  static const String redirectUrl = 'https://developer.onepay.lk/';

  // The SDK service relays these calls and gives up a little before these
  // limits (answering HTTP 504), so its answer, not our clock, decides.

  /// How long to wait for the hosted card page request. The Onepay card
  /// service times out after 60 s.
  static const Duration hostedCardPageTimeout = Duration(seconds: 70);

  /// How long to wait for the card service to start a payment.
  static const Duration cardRequestTimeout = Duration(seconds: 65);

  /// How long to wait for a wallet service to send the approval request. The
  /// Qplus service answers only after Qplus itself did.
  static const Duration walletRequestTimeout = Duration(seconds: 35);

  /// Releases the underlying connection pool.
  void close() => _http.close();

  /// The identity hash is lowercase hex SHA-256 output; anything else cannot
  /// match a registered identifier.
  static final RegExp _identityHashFormat = RegExp(r'^[0-9a-f]{64}$');

  static const String _identityRejected =
      'Onepay did not accept this app\'s identity. Check that identityHash '
      'is the lowercase HMAC-SHA256 (keyed with your hash salt) of '
      '"onepay-sdk-id|<platform>|<package name / bundle id>", made on your '
      'server, and that the package name / bundle id is registered with '
      'Onepay for this platform.';

  String? _identityProblem() =>
      _identityHashFormat.hasMatch(identityHash)
          ? null
          : 'identityHash must be 64 lowercase hex characters. See '
              'docs/merchant-hashes.md.';

  // ---- Phase 1 ----------------------------------------------------------------
  @override
  Future<CheckoutTransaction> startTransaction({
    required PaymentRequest request,
  }) async {
    final problems = request.validate();
    if (problems.isNotEmpty) {
      // The customer only sees a generic message (see
      // `OnepayApiException.userMessage`); this tells the developer why.
      _log(
        '✗ start transaction: invalid PaymentRequest: ${problems.join(' ')}',
      );
      throw OnepayApiException(
        OnepayApiErrorKind.configuration,
        problems.join(' '),
      );
    }
    final hashProblems = request.validateHash();
    if (hashProblems.isNotEmpty) {
      _log('✗ start transaction: ${hashProblems.join(' ')}');
      throw OnepayApiException(
        OnepayApiErrorKind.configuration,
        hashProblems.join(' '),
      );
    }
    final identityProblem = _identityProblem();
    if (identityProblem != null) {
      _log('✗ start transaction: $identityProblem');
      throw OnepayApiException(
        OnepayApiErrorKind.configuration,
        identityProblem,
      );
    }
    final customer = request.customer;
    final fields = <String, Object?>{
      'currency': request.currency,
      'amount': request.amount,
      'app_id': appId,
      'reference': request.orderId,
      'customer_first_name': customer.firstName,
      'customer_last_name': customer.lastName,
      'customer_phone_number': customer.phone,
      'customer_email': customer.email,
      'transaction_redirect_url': redirectUrl,
      // The merchant's keyed hash of the package name / bundle id and the
      // platform; Onepay checks it against the identifiers registered for
      // this app.
      'sdk_identity': identityHash,
    };
    // The merchant's server signs app_id, currency and amount; the hash is
    // sent as the last field of the body.
    final hash = request.checkoutHash!;
    final Map<String, Object?> json;
    try {
      json = await _send(
        'create checkout',
        'POST',
        environment.checkoutUri('/checkout/sdk/'),
        headers: {
          'Authorization': appToken,
          'Content-Type': 'application/json',
        },
        body: jsonEncode({...fields, 'hash': hash}),
      );
    } on OnepayApiException catch (e) {
      if (e.httpStatus == 403) {
        // No registered identifier matches the identity hash.
        _log('✗ create checkout: $_identityRejected (app $appId)');
        throw OnepayApiException(
          OnepayApiErrorKind.configuration,
          _identityRejected,
          httpStatus: e.httpStatus,
          backendStatus: e.backendStatus,
          backendMessage: e.backendMessage,
        );
      }
      rethrow;
    }
    final data = json['data'];
    return switch (data) {
      {
        'ipg_transaction_id': final String id,
        'client_secret': final String secret,
      }
          when id.isNotEmpty && secret.isNotEmpty =>
        CheckoutTransaction(
          ipgTransactionId: id,
          clientSecret: secret,
          identityHash: identityHash,
          sessionLifetime: switch (data) {
            {'client_secret_expires_in': final int seconds} when seconds > 0 =>
              Duration(seconds: seconds),
            _ => null,
          },
        ),
      _ =>
        throw const OnepayApiException(
          OnepayApiErrorKind.invalid,
          'Create checkout response had no ipg_transaction_id or client_secret.',
        ),
    };
  }

  @override
  Future<PaymentOptions> fetchPaymentOptions({
    required CheckoutTransaction transaction,
  }) async {
    // The SDK's own verify call. The client secret is valid for this one
    // transaction only.
    final json = await _send(
      'verify gateway',
      'POST',
      environment.merchantUri('/sdk/verify/'),
      headers: _sessionHeaders(transaction),
      body: jsonEncode({'onepay_transaction_id': transaction.ipgTransactionId}),
    );
    return PaymentOptions.fromVerifyResponse(json);
  }

  // ---- Card discounts -----------------------------------------------------------
  // On the merchant host, and public: no credentials.
  static const String _discountListPath = '/transaction/discount/banks/';
  static const String _discountApplyPath = '/transaction/discount/apply/';
  static const String _discountResetPath = '/transaction/discount/reset/';

  @override
  Future<List<CardDiscount>> fetchDiscounts({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  }) async => CardDiscount.listFromResponse(
    await _send(
      'eligible discounts',
      'GET',
      environment.merchantUri(_discountListPath, {
        'id': transaction.ipgTransactionId,
      }),
      headers: const {},
    ),
  );

  @override
  Future<AppliedDiscount> applyDiscount({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required CardDiscount discount,
  }) async => AppliedDiscount.fromResponse(
    await _send(
      'apply discount',
      'GET',
      environment.merchantUri(_discountApplyPath, {
        'transaction_id': transaction.ipgTransactionId,
        'discount_id': discount.discountId,
      }),
      headers: const {},
    ),
  );

  @override
  Future<int> resetDiscount({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  }) async => totalFromResetResponse(
    await _send(
      'reset discount',
      'GET',
      environment.merchantUri(_discountResetPath, {
        'transaction_id': transaction.ipgTransactionId,
      }),
      headers: const {},
    ),
  );

  /// Headers of the calls authorised by the transaction's client secret,
  /// which only works together with the identity hash it was issued for.
  static Map<String, String> _sessionHeaders(CheckoutTransaction transaction) =>
      {
        'Authorization': 'Bearer ${transaction.clientSecret}',
        'X-Onepay-Sdk-Identifier': transaction.identityHash,
        'Content-Type': 'application/json',
      };

  /// Sends a request and returns the decoded JSON object, mapping every
  /// failure to an [OnepayApiException].
  Future<Map<String, Object?>> _send(
    String name,
    String method,
    Uri uri, {
    required Map<String, String> headers,
    String? body,
    Duration? timeout,
    bool checkBodyStatus = true,
  }) async {
    _log('→ $name: $method ${_redactUri(uri)}');
    _log('  headers: ${_redactHeaders(headers)}');
    if (body != null) _log('  body: ${_maskBody(body)}');
    final watch = Stopwatch()..start();

    final http.Response response;
    try {
      final call =
          method == 'POST'
              ? _http.post(uri, headers: headers, body: body)
              : _http.get(uri, headers: headers);
      response = await call.timeout(timeout ?? this.timeout);
    } on TimeoutException {
      _log('✗ $name: timed out after ${watch.elapsedMilliseconds} ms');
      throw const OnepayApiException(
        OnepayApiErrorKind.timeout,
        'The request timed out.',
      );
    } on http.ClientException catch (e) {
      _log('✗ $name: network error: ${e.message}');
      throw OnepayApiException(OnepayApiErrorKind.network, e.message);
    }
    _log(
      '← $name: HTTP ${response.statusCode} in ${watch.elapsedMilliseconds} ms',
    );
    _log(
      '  body: ${_maskBody(utf8.decode(response.bodyBytes, allowMalformed: true))}',
    );

    final code = response.statusCode;
    final failure =
        code < 200 || code >= 300 ? _errorBody(response.bodyBytes) : null;
    OnepayApiException error(OnepayApiErrorKind kind, String message) =>
        OnepayApiException(
          kind,
          message,
          httpStatus: code,
          backendStatus: failure?.status,
          backendMessage: failure?.message,
        );
    if (code == 401 || code == 403) {
      throw error(
        OnepayApiErrorKind.unauthorized,
        'Credentials were rejected (HTTP $code). The payment session may '
        'have expired.',
      );
    }
    if (code == 408 || code == 504) {
      // The server (or a gateway in front of it) gave up waiting.
      throw error(
        OnepayApiErrorKind.timeout,
        'The server timed out (HTTP $code).',
      );
    }
    if (code >= 500) {
      throw error(OnepayApiErrorKind.server, 'HTTP $code.');
    }
    if (code == 400) {
      // The API rejected the request itself (invalid body, app currency not
      // enabled, ...). Retrying cannot help, so report it as a configuration
      // problem and keep the API's reason for the developer.
      throw error(
        OnepayApiErrorKind.configuration,
        _rejectionReason(response.bodyBytes),
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw error(
        OnepayApiErrorKind.invalid,
        'Response was not JSON (HTTP $code).',
      );
    }
    if (decoded is! Map<String, Object?>) {
      throw error(
        OnepayApiErrorKind.invalid,
        'Response was not a JSON object.',
      );
    }

    // The API repeats the status in the body.
    final status = decoded['status'];
    if (code < 200 ||
        code >= 300 ||
        (checkBodyStatus && status is int && status != 200)) {
      final message = decoded['message'];
      throw error(
        status == 400
            ? OnepayApiErrorKind.configuration
            : OnepayApiErrorKind.server,
        message is String ? message : 'Request failed (HTTP $code).',
      );
    }
    return decoded;
  }

  /// `status` and `message` of an error body, when it has them.
  static ({int? status, String? message}) _errorBody(List<int> bodyBytes) {
    try {
      final body = jsonDecode(utf8.decode(bodyBytes));
      if (body is Map<String, Object?>) {
        final status = body['status'];
        final message = body['message'];
        return (
          status: status is int ? status : null,
          message: message is String ? message : null,
        );
      }
    } on FormatException {
      // Not JSON; there is nothing to extract.
    }
    return (status: null, message: null);
  }

  /// Developer-facing reason of an HTTP 400: the body's `message` and `error`
  /// (e.g. `Invalid request body: orderId: Ensure this field has at least 10
  /// characters.`), or a generic line when the body is not the usual JSON.
  static String _rejectionReason(List<int> bodyBytes) {
    const fallback = 'The request was rejected by Onepay (HTTP 400).';
    try {
      final body = jsonDecode(utf8.decode(bodyBytes));
      if (body is! Map<String, Object?>) return fallback;
      final parts = [
        for (final key in const ['message', 'error'])
          if (body[key] case final String text when text.trim().isNotEmpty)
            text.trim(),
      ];
      return parts.isEmpty ? fallback : parts.join(': ');
    } on FormatException {
      return fallback;
    }
  }

  // ---- Debug logging ------------------------------------------------------------
  void _log(String message) {
    if (debugLogs) debugPrint('[OnepayIpg] $message');
  }

  static String _redactUri(Uri uri) =>
      uri.queryParameters.containsKey('hash')
          ? uri
              .replace(
                queryParameters: {...uri.queryParameters, 'hash': '<redacted>'},
              )
              .toString()
          : uri.toString();

  static const _secretHeaders = {'authorization', 'x-onepay-sdk-identifier'};

  static Map<String, String> _redactHeaders(Map<String, String> headers) => {
    for (final e in headers.entries)
      e.key:
          _secretHeaders.contains(e.key.toLowerCase()) ? '<redacted>' : e.value,
  };

  /// Keys whose values never reach the log: credentials, and the customer's
  /// contact details.
  static const _maskedKeys = {
    'hash',
    'hash_salt',
    'sdk_identity',
    'client_secret',
    'app_token',
    'customer_phone_number',
    'customer_email',
    'phone_number',
    'card',
    'token',
  };

  /// Re-encodes a JSON [body] with [_maskedKeys] hidden, at any depth.
  static String _maskBody(String body) {
    Object? mask(Object? v) => switch (v) {
      Map<String, Object?>() => {
        for (final e in v.entries)
          e.key: _maskedKeys.contains(e.key) ? '<masked>' : mask(e.value),
      },
      List<Object?>() => [for (final e in v) mask(e)],
      _ => v,
    };
    try {
      return jsonEncode(mask(jsonDecode(body)));
    } on FormatException {
      return '<not json>';
    }
  }

  // ---- Hosted card page (PAYCORP) ---------------------------------------------
  @override
  Future<HostedChallenge> requestHostedCardPage({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
  }) async {
    final json = await _send(
      'request card page',
      'POST',
      _sdkUri('/card/hosted-page/'),
      headers: _sessionHeaders(transaction),
      // The SDK service takes the transaction from the client secret.
      body: jsonEncode(const <String, Object?>{}),
      timeout: hostedCardPageTimeout,
    );
    final data = json['responseData'];
    final page = switch (data) {
      {'paymentPageUrl': final String url} => Uri.tryParse(url),
      _ => null,
    };
    // Only ever load an https page in the sheet.
    if (page == null || page.scheme != 'https' || page.host.isEmpty) {
      throw const OnepayApiException(
        OnepayApiErrorKind.invalid,
        'Card page response had no https paymentPageUrl.',
      );
    }
    final reqId = switch (data) {
      {'reqid': final String id} when id.isNotEmpty => id,
      _ => transaction.ipgTransactionId,
    };
    return HostedChallenge(
      sessionId: reqId,
      returnUrl: Uri.parse(redirectUrl),
      url: page,
    );
  }

  // ---- Own card form (MPGS) -----------------------------------------------------
  @override
  Future<CardChargeResult> chargeCard({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required int providerId,
    required CardDetails card,
    required bool saveCard,
  }) async {
    final route = CardRoute.forNumber(card.number);
    final String encrypted;
    try {
      encrypted = encryptCardDetails(
        card,
        publicKeyPem: environment.cardEncryptionPublicKey,
      );
    } on Object {
      // Never include card data in the message.
      throw const OnepayApiException(
        OnepayApiErrorKind.configuration,
        'The card details could not be encrypted.',
      );
    }
    // The SDK service adds the transaction, app and order reference from the
    // client secret.
    final body = jsonEncode({
      // Id of the merchant's provider assignment (`provider_keys[].id`).
      'provider_id': providerId,
      'gateway_type': route.gatewayType,
      'card_type': route.cardType,
      'card_brand': route.cardBrand,
      'card': encrypted,
      'device': buildDeviceDetails(),
    });
    final Map<String, Object?> json;
    try {
      json = await _send(
        'card payment',
        'POST',
        _sdkUri('/card/charge/'),
        headers: _sessionHeaders(transaction),
        body: body,
        timeout: cardRequestTimeout,
        // The body's status is interpreted below, not treated as a failure.
        checkBodyStatus: false,
      );
    } on OnepayApiException catch (e) {
      // No answer at all (offline, timeout) stays an exception; any HTTP
      // error from the card service is a payment failure the customer reads.
      if (e.httpStatus == null || e.kind == OnepayApiErrorKind.timeout) {
        rethrow;
      }
      _log(
        '  card service error: status ${e.backendStatus}, '
        'message ${e.backendMessage}',
      );
      return ChargeFinished(
        _failureFor(e.backendStatus, e.backendMessage) ?? _gatewayError,
      );
    }
    return _interpretCardResponse(json, transaction);
  }

  // Statuses of the card service's `status` field. 1000 is success; the rest
  // are failures (it uses them with HTTP 200 as well as 400).
  static const int _successStatus = 1000;
  static const int _initiateFailedStatus = 1003;
  static const int _unsubscribedStatus = 1002;
  static const String _initiateFailedMessage = 'card_payment_initiate_failed';

  static const Declined _merchantUnavailable = Declined(
    title: 'Card payments unavailable',
    message:
        'This merchant cannot take card payments right now. No money was '
        'taken. Please use another payment method.',
    code: Declined.merchantUnavailableCode,
  );

  /// The failure a card service [status] / [message] stands for, or null when
  /// they do not describe one (a missing or successful status).
  static Declined? _failureFor(int? status, String? message) {
    if (status == _initiateFailedStatus || message == _initiateFailedMessage) {
      return _checkCardDetails;
    }
    if (status == _unsubscribedStatus) return _merchantUnavailable;
    if (status == null || status == _successStatus || status == 200) {
      return null;
    }
    return _gatewayError;
  }

  static const Declined _checkCardDetails = Declined(
    title: 'Check your card details',
    message:
        'We could not process this card. Please recheck the card number, '
        'expiry date and security code, then try again. No money was taken.',
    code: _initiateFailedMessage,
  );

  static const Declined _gatewayError = Declined(
    title: 'Payment service unavailable',
    message:
        'The payment gateway could not process this payment right now. '
        'No money was taken. Please try again in a moment, or use another '
        'payment method.',
    code: Declined.gatewayErrorCode,
  );

  static const Declined _rejectedByBank = Declined(
    title: 'Card declined',
    message:
        "Your bank didn't accept this card. No money was taken. Try "
        'another card or a different payment method.',
    code: 'rejected_by_bank',
  );

  /// Reads the card service's answer:
  ///
  /// * `data.acs_url` + `data.acs_creq`: 3-D Secure is needed.
  /// * `data.redirect_url`: the payment finished without 3-D Secure.
  /// * empty `data`: accepted, the result arrives later.
  /// * any other `data`: the bank rejected the card.
  ///
  /// The payment is finished or pending in the middle two cases; the sheet
  /// then asks for the transaction result instead of trusting the response.
  CardChargeResult _interpretCardResponse(
    Map<String, Object?> json,
    CheckoutTransaction transaction,
  ) {
    final status = json['status'];
    final failure = _failureFor(
      status is int ? status : int.tryParse('$status'),
      json['message'] is String ? json['message'] as String : null,
    );
    // An error status is a failure even with HTTP 200 and no data (a 1001
    // "invalid request" must not look like an accepted payment).
    if (failure != null) {
      // A generic failure that carries data (e.g. 1005 "Authentication
      // Failed") means the bank rejected the card.
      final data = json['data'];
      if (identical(failure, _gatewayError) && data is Map && data.isNotEmpty) {
        return const ChargeFinished(_rejectedByBank);
      }
      _log('  card service failure: status $status, ${json['message']}');
      return ChargeFinished(failure);
    }
    final data = json['data'];
    if (data == null || (data is Map && data.isEmpty)) {
      return const ChargePending();
    }
    if (data is! Map<String, Object?>) {
      throw const OnepayApiException(
        OnepayApiErrorKind.invalid,
        'Card service response had an unexpected data field.',
      );
    }
    final redirect = data['redirect_url'];
    if (redirect is String && redirect.isNotEmpty) {
      return const ChargePending();
    }
    final acsUrl = data['acs_url'];
    final creq = data['acs_creq'];
    if (acsUrl != null || creq != null) {
      final acs = acsUrl is String ? Uri.tryParse(acsUrl) : null;
      if (acs == null ||
          acs.scheme != 'https' ||
          acs.host.isEmpty ||
          creq is! String ||
          creq.isEmpty) {
        throw const OnepayApiException(
          OnepayApiErrorKind.invalid,
          'Card service returned an invalid 3-D Secure challenge.',
        );
      }
      return ChallengeRequired(
        HostedChallenge(
          sessionId: transaction.ipgTransactionId,
          returnUrl: Uri.parse(redirectUrl),
          html: _threeDsForm(acs, creq),
          displayHost: acs.host,
        ),
      );
    }
    return const ChargeFinished(_rejectedByBank);
  }

  /// The page that posts the 3-D Secure challenge request (`creq`) to the
  /// bank's ACS as soon as it loads.
  static String _threeDsForm(Uri acsUrl, String creq) {
    const esc = HtmlEscape(HtmlEscapeMode.attribute);
    return '<!DOCTYPE html><html><head>'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '</head><body onload="document.forms[0].submit()">'
        '<form method="POST" action="${esc.convert(acsUrl.toString())}">'
        '<input type="hidden" name="creq" value="${esc.convert(creq)}">'
        '<noscript><button type="submit">Continue</button></noscript>'
        '</form></body></html>';
  }

  // ---- Transaction result -------------------------------------------------------
  @override
  Future<PaymentOutcome?> checkPaymentResult({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required String paidWith,
  }) async => (await _fetchStatus(
    transaction,
  )).toOutcome(request: request, paidWith: paidWith);

  Future<TransactionStatus> _fetchStatus(
    CheckoutTransaction transaction,
  ) async {
    final json = await _send(
      'transaction status',
      'POST',
      environment.checkoutUri('/transaction/status/'),
      headers: {'Authorization': appToken, 'Content-Type': 'application/json'},
      body: jsonEncode({
        'app_id': appId,
        'onepay_transaction_id': transaction.ipgTransactionId,
      }),
    );
    final status = TransactionStatus.fromResponse(json);
    _log('  transaction status: ${status.state.name} (${status.rawStatus})');
    return status;
  }

  @override
  Future<PaymentOutcome> awaitPaymentResult({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required String paidWith,
  }) async {
    final elapsed = Stopwatch()..start();
    var checks = 0;
    var failures = 0;
    while (true) {
      try {
        final outcome = await checkPaymentResult(
          request: request,
          transaction: transaction,
          paidWith: paidWith,
        );
        if (outcome != null) return outcome;
        failures = 0;
      } on OnepayApiException catch (e) {
        // A bad token or request will not fix itself; a dropped connection
        // or a busy server might.
        final transient =
            e.kind == OnepayApiErrorKind.network ||
            e.kind == OnepayApiErrorKind.timeout ||
            e.kind == OnepayApiErrorKind.server;
        if (!transient || ++failures >= maxStatusFailures) rethrow;
      }
      checks++;
      if (elapsed.elapsed >= resultWait) return const Unconfirmed();
      await Future<void>.delayed(pollInterval(checks));
    }
  }

  @override
  Future<PaymentOutcome> completeHostedChallenge({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required HostedChallenge challenge,
    required Uri returnedUri,
    required String paidWith,
  }) => awaitPaymentResult(
    request: request,
    transaction: transaction,
    paidWith: paidWith,
  );

  // ---- Wallets (FriMi, Qplus) ---------------------------------------------------
  /// What a wallet's own values in `transaction_status` start with, by provider
  /// key. A wallet missing here has no charge call yet (HelaPay).
  static const Map<String, String> _walletStatusPrefix = {
    'FRIMI': 'FRIMI',
    'Q-PLUS': 'Q_PLUS',
  };

  @override
  Future<WalletRequestResult> requestWalletPayment({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required WalletProvider wallet,
    required String phoneNational,
  }) async {
    // Wallets expect the ten-digit form, 0771234567, however it was typed.
    final mobile =
        phoneNational.startsWith('0') ? phoneNational : '0$phoneNational';
    final Uri uri;
    final String phone;
    switch (wallet.providerKey.toUpperCase()) {
      case 'FRIMI':
        if (!environment.frimiAvailable) {
          _log('✗ FriMi request: FriMi only works in production.');
          return WalletMessages.notAvailable(wallet);
        }
        uri = _sdkUri('/wallet/frimi/');
        phone = encryptPhoneNumber(
          mobile,
          publicKeyPem: environment.cardEncryptionPublicKey,
        );
      case 'Q-PLUS':
        uri = _sdkUri('/wallet/qplus/');
        phone = mobile;
      default:
        _log('✗ ${wallet.name} request: not implemented yet.');
        return WalletMessages.notAvailable(wallet);
    }
    final Map<String, Object?> json;
    try {
      json = await _send(
        '${wallet.name} request',
        'POST',
        uri,
        headers: _sessionHeaders(transaction),
        body: jsonEncode({'phone_number': phone}),
        timeout: walletRequestTimeout,
        // FriMi reports errors with HTTP 200 and Qplus success is 201.
        checkBodyStatus: false,
      );
    } on OnepayApiException catch (e) {
      // It may have reached the wallet app. Sending another could charge twice,
      // so wait for the result instead.
      if (e.kind == OnepayApiErrorKind.timeout) {
        return const WalletRequestSent();
      }
      if (e.httpStatus == null) rethrow;
      return e.httpStatus == 400
          ? _walletRejection(wallet, e.backendMessage, null)
          : WalletMessages.serviceDown(wallet);
    }
    final status = json['status'];
    final message = json['message'];
    return switch (status is int ? status : int.tryParse('$status')) {
      200 || 201 => const WalletRequestSent(),
      400 => _walletRejection(
        wallet,
        message is String ? message : null,
        json['data'],
      ),
      _ => WalletMessages.serviceDown(wallet),
    };
  }

  /// Turns a wallet service's 400 into something the customer can act on.
  static WalletRequestResult _walletRejection(
    WalletProvider wallet,
    String? message,
    Object? data,
  ) {
    final m = (message ?? '').toLowerCase();
    // Qplus: this transaction is paid already; the status check will say so.
    if (m.contains('already completed')) return const WalletRequestSent();
    if (m.contains('inactive')) return WalletMessages.notRegistered(wallet);
    // Not the customer's number: an unknown transaction, or a public key that
    // does not match the service's.
    if (m.contains('transaction not found') ||
        '$data'.toLowerCase().contains('decrypt')) {
      return WalletMessages.notAvailable(wallet);
    }
    return WalletMessages.checkNumber(wallet);
  }

  @override
  Future<PaymentOutcome> awaitWalletApproval({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required WalletProvider wallet,
    required String paidWith,
    required Duration timeout,
  }) async {
    final prefix = _walletStatusPrefix[wallet.providerKey.toUpperCase()];
    if (prefix == null) throw _notYet;
    // Wall-clock time: the customer is in the wallet app, where this one may be
    // suspended.
    final deadline = clock.now().add(timeout);
    var checks = 0;
    var failures = 0;
    while (true) {
      final last = !clock.now().isBefore(deadline);
      try {
        final outcome = (await _fetchStatus(transaction)).toWalletOutcome(
          request: request,
          paidWith: paidWith,
          wallet: wallet,
          statusPrefix: prefix,
        );
        if (outcome != null) return outcome;
        if (last) return const Unconfirmed();
        failures = 0;
      } on OnepayApiException catch (e) {
        if (e.kind == OnepayApiErrorKind.unauthorized ||
            e.kind == OnepayApiErrorKind.configuration) {
          rethrow;
        }
        // Keep asking until the time is up; then allow a few more tries, as the
        // connection is often still coming back with the app.
        failures++;
        if (last && failures >= maxStatusFailures) return const Unconfirmed();
      }
      checks++;
      final left = deadline.difference(clock.now());
      final pause = pollInterval(checks);
      // Check once right when the time is up.
      await Future<void>.delayed(
        left > Duration.zero && left < pause ? left : pause,
      );
    }
  }

  // ---- Google Pay ---------------------------------------------------------------
  static const Declined _googlePayDeclined = Declined(
    title: 'Google Pay payment declined',
    message:
        "Your bank didn't approve this payment. No money was taken. Try "
        'another card in Google Pay or a different payment method.',
    code: 'rejected_by_bank',
  );

  @override
  Future<CardChargeResult> chargeGooglePay({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required GooglePaySetup setup,
    required String paymentDataJson,
    required String paidWith,
  }) async {
    final card = _googlePayCard(paymentDataJson);
    final Map<String, Object?> json;
    try {
      json = await _send(
        'Google Pay payment',
        'POST',
        _sdkUri('/google-pay/'),
        headers: _sessionHeaders(transaction),
        body: jsonEncode({
          // The card service reads it as a string.
          'provider_id': setup.providerId,
          'token': card.token,
          'card_network': card.network,
          'card_last4': card.last4,
          // Without them the card service always asks for 3-D Secure.
          if (card.assurance != null) 'assurance_details': card.assurance,
        }),
        timeout: cardRequestTimeout,
        checkBodyStatus: false,
      );
    } on OnepayApiException catch (e) {
      // The charge may have reached the bank: ask for the result rather than
      // let the customer pay again.
      if (e.kind == OnepayApiErrorKind.timeout) return const ChargePending();
      if (e.httpStatus == null) rethrow;
      _log(
        '  Google Pay error: status ${e.backendStatus}, ${e.backendMessage}',
      );
      return const ChargeFinished(_gatewayError);
    }
    final status = '${json['status']}';
    switch (status) {
      case '0':
        // Paid, says the card service; the status call confirms it.
        return const ChargePending();
      case '3ds_pending':
        return _interpretCardResponse({
          'status': 200,
          'data': json['data'],
        }, transaction);
      case '1005':
        _log('  Google Pay declined: ${json['message']}');
        return const ChargeFinished(_googlePayDeclined);
      default:
        _log('  Google Pay failure: status $status, ${json['message']}');
        return const ChargeFinished(_gatewayError);
    }
  }

  /// The parts of Google's `PaymentData` the card service needs.
  static ({
    String token,
    String? network,
    String? last4,
    Map<String, Object?>? assurance,
  })
  _googlePayCard(String paymentDataJson) {
    const invalid = OnepayApiException(
      OnepayApiErrorKind.invalid,
      'Google Pay returned no payment token.',
    );
    final Object? data;
    try {
      data = jsonDecode(paymentDataJson);
    } on FormatException {
      throw invalid;
    }
    if (data case {
      'paymentMethodData':
          {'tokenizationData': {'token': final String token}} &&
          final Map<String, Object?> method,
    } when token.isNotEmpty) {
      final info = method['info'];
      String? text(String key) =>
          info is Map<String, Object?> && info[key] is String
              ? info[key] as String
              : null;
      final assurance =
          info is Map<String, Object?> ? info['assuranceDetails'] : null;
      return (
        token: token,
        network: text('cardNetwork'),
        last4: text('cardDetails'),
        assurance: assurance is Map<String, Object?> ? assurance : null,
      );
    }
    throw invalid;
  }

  // ---- Not implemented yet ------------------------------------------------------
  static const OnepayApiException _notYet = OnepayApiException(
    OnepayApiErrorKind.configuration,
    'This payment call is not implemented in the HTTP client yet.',
  );
}
