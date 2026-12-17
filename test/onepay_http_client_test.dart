import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onepay_ipg/onepay_ipg.dart';

/// Opaque values the merchant's server made; the plugin forwards them as
/// given, so any 64 hex characters will do here.
const _checkoutHash =
    '1234567890abcdef1234567890abcdef1234567890abcdef1234567890abcdef';
const _identityHash =
    'fedcba0987654321fedcba0987654321fedcba0987654321fedcba0987654321';

const _request = PaymentRequest(
  merchantName: 'OneTicket.lk',
  orderId: 'OT-88213456',
  amountMinor: 10000,
  customer: CustomerInfo(
    firstName: 'Johe',
    lastName: 'Dohe',
    phone: '+94771234567',
    email: 'onepay@spemai.com',
  ),
  checkoutHash: _checkoutHash,
);

const _created =
    '{"status":200,"message":"ok","data":{"ipg_transaction_id":"SN5H1",'
    '"amount":{"gross_amount":100},"gateway":{"redirect_url":"https://x"},'
    '"client_secret":"ocs_NEW","client_secret_expires_at":1900000000,'
    '"client_secret_expires_in":1800}}';

const _verified = '''
{"status":200,"message":"Transaction Verify Successfully","data":{
 "transaction_status":"KOKO_APPROVED","currency":"LKR",
 "app":{"app_id":"A","app_name":"OneTicket.lk","app_token":"SECRET-TOKEN","hash_salt":"SECRET-SALT"},
 "provider_keys":[
  {"id":1,"key":"MASTERCARD","merchant_identifier":"LIVE-MPGS-SEYLAN-NON-EMERGING-LKR"},
  {"id":2,"key":"FRIMI","merchant_identifier":"LIVE-FRIMI"},
  {"id":3,"key":"HELAPAY","merchant_identifier":"LIVE-HELAPAY"},
  {"id":4,"key":"Q-PLUS","merchant_identifier":"LIVE-QPLUS"},
  {"id":5,"key":"KOKOPAY","merchant_identifier":"KOKOPAY"},
  {"id":6,"key":"GPAY-LKR","merchant_identifier":"GPAY-MPGS-LKR-NON-EMERGING"}]}}''';

const _tx = CheckoutTransaction(
  ipgTransactionId: 'SN5H1',
  clientSecret: 'ocs_TEST',
  identityHash: _identityHash,
);

OnepayHttpClient _client(
  MockClient mock, {
  OnepayEnvironment env = OnepayEnvironment.sandbox,
}) => OnepayHttpClient(
  environment: env,
  // TODO(release): drop once the live SDK service address is set.
  sdkBaseUrlOverride:
      env == OnepayEnvironment.production
          ? 'https://sdk.test/api/v1/sdk'
          : null,
  appId: 'APP1',
  appToken: 'TOKEN1',
  identityHash: _identityHash,
  httpClient: mock,
);

Future<OnepayApiErrorKind> _kindOf(Future<Object?> f) async {
  try {
    await f;
  } on OnepayApiException catch (e) {
    return e.kind;
  }
  fail('Expected an OnepayApiException');
}

void main() {
  group('startTransaction', () {
    test('posts the body with the merchant\'s two hashes, and returns the '
        'transaction with its client secret', () async {
      late http.Request seen;
      final client = _client(
        MockClient((r) async {
          seen = r;
          return http.Response(_created, 200);
        }),
      );

      final tx = await client.startTransaction(request: _request);

      expect(tx.ipgTransactionId, 'SN5H1');
      expect(tx.clientSecret, 'ocs_NEW');
      expect(tx.identityHash, _identityHash);
      expect(tx.sessionLifetime, const Duration(minutes: 30));
      expect(tx.toString(), isNot(contains('ocs_NEW')));
      expect(seen.method, 'POST');
      expect(seen.url.host, 'onepay-api-manager-uat.onepayapi.lk');
      expect(seen.url.path, '/v3/checkout/sdk/');
      expect(seen.headers['Authorization'], 'TOKEN1');
      expect(seen.headers['Content-Type'], startsWith('application/json'));
      final body = jsonDecode(seen.body) as Map<String, Object?>;
      // The hash is the last field, as before.
      expect(body.keys.last, 'hash');
      final hash = body.remove('hash');
      expect(body, {
        'currency': 'LKR',
        'amount': 100.0,
        'app_id': 'APP1',
        'reference': 'OT-88213456',
        'customer_first_name': 'Johe',
        'customer_last_name': 'Dohe',
        'customer_phone_number': '+94771234567',
        'customer_email': 'onepay@spemai.com',
        'transaction_redirect_url': 'https://developer.onepay.lk/',
        // Neither the package name nor the platform is sent.
        'sdk_identity': _identityHash,
      });
      expect(seen.url.queryParameters, isEmpty);
      // Made on the merchant's server and forwarded unchanged.
      expect(hash, _checkoutHash);
    });

    test('an unregistered app identity is a configuration error', () async {
      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = original);
      final client = OnepayHttpClient(
        environment: OnepayEnvironment.sandbox,
        appId: 'APP1',
        appToken: 'TOKEN1',
        identityHash: _identityHash,
        debugLogs: true,
        httpClient: MockClient(
          (_) async => http.Response(
            '{"status":403,"message":"Unregistered app identifier",'
            '"error":"This app is not registered. Contact OnePay."}',
            403,
          ),
        ),
      );

      try {
        await client.startTransaction(request: _request);
        fail('Expected an OnepayApiException');
      } on OnepayApiException catch (e) {
        expect(e.kind, OnepayApiErrorKind.configuration);
        expect(e.httpStatus, 403);
        expect(e.message, contains('did not accept this app'));
      }
      expect(logs.join('\n'), contains('did not accept this app'));
    });

    test('a response without a client secret is invalid', () async {
      final client = _client(
        MockClient(
          (_) async => http.Response(
            '{"status":200,"data":{"ipg_transaction_id":"SN5H1"}}',
            200,
          ),
        ),
      );
      expect(
        await _kindOf(client.startTransaction(request: _request)),
        OnepayApiErrorKind.invalid,
      );
    });

    test('a session without a lifetime never expires on its own', () async {
      final client = _client(
        MockClient(
          (_) async => http.Response(
            '{"status":200,"data":{"ipg_transaction_id":"SN5H1",'
            '"client_secret":"ocs_NEW"}}',
            200,
          ),
        ),
      );
      final tx = await client.startTransaction(request: _request);
      expect(tx.sessionLifetime, isNull);
    });

    test('fails without calling the network when the checkout hash is '
        'missing or malformed', () async {
      var calls = 0;
      final client = _client(
        MockClient((_) async {
          calls++;
          return http.Response(_created, 200);
        }),
      );
      for (final hash in [null, '', 'abc', 'z' * 64]) {
        final request = PaymentRequest(
          merchantName: 'OneTicket.lk',
          orderId: 'OT-88213456',
          amountMinor: 10000,
          customer: _request.customer,
          checkoutHash: hash,
        );
        try {
          await client.startTransaction(request: request);
          fail('Expected an OnepayApiException for "$hash"');
        } on OnepayApiException catch (e) {
          expect(e.kind, OnepayApiErrorKind.configuration);
          expect(e.message, contains('checkoutHash'));
        }
      }
      expect(calls, 0);
    });

    test('fails without calling the network when the identity hash is '
        'malformed', () async {
      var calls = 0;
      final client = OnepayHttpClient(
        environment: OnepayEnvironment.sandbox,
        appId: 'APP1',
        appToken: 'TOKEN1',
        // Not 64 lowercase hex characters.
        identityHash: 'lk.onepay.test',
        httpClient: MockClient((_) async {
          calls++;
          return http.Response(_created, 200);
        }),
      );
      try {
        await client.startTransaction(request: _request);
        fail('Expected an OnepayApiException');
      } on OnepayApiException catch (e) {
        expect(e.kind, OnepayApiErrorKind.configuration);
        expect(e.message, contains('identityHash'));
      }
      expect(calls, 0);
    });

    test('never logs the identity hash or the checkout hash', () async {
      final lines = <String>[];
      final original = debugPrint;
      debugPrint = (m, {wrapWidth}) => lines.add(m ?? '');
      addTearDown(() => debugPrint = original);
      final client = OnepayHttpClient(
        environment: OnepayEnvironment.sandbox,
        appId: 'APP1',
        appToken: 'TOKEN1',
        identityHash: _identityHash,
        debugLogs: true,
        httpClient: MockClient((_) async => http.Response(_created, 200)),
      );
      final tx = await client.startTransaction(request: _request);
      await client
          .fetchPaymentOptions(transaction: tx)
          .then<void>((_) {}, onError: (_) {});
      debugPrint = original;
      expect(lines, isNotEmpty);
      final log = lines.join('\n');
      expect(log, isNot(contains(_identityHash)));
      expect(log, isNot(contains(_checkoutHash)));
      expect(log, isNot(contains('ocs_NEW')));
    });

    test('rejects an invalid request without calling the network', () async {
      var calls = 0;
      final client = _client(
        MockClient((_) async {
          calls++;
          return http.Response(_created, 200);
        }),
      );
      // Amount, currency and orderId are guarded by constructor asserts, so
      // an invalid customer is the way to reach the client's runtime check
      // (in release builds the asserts are gone and validate() covers all).
      const invalid = PaymentRequest(
        merchantName: 'OneTicket.lk',
        orderId: 'OT-88213456',
        amountMinor: 10000,
        customer: CustomerInfo(
          firstName: 'Johe',
          lastName: 'Dohe',
          phone: '',
          email: 'not-an-email',
        ),
      );

      final logs = <String>[];
      final original = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = original);

      try {
        await client.startTransaction(request: invalid);
        fail('Expected an OnepayApiException');
      } on OnepayApiException catch (e) {
        expect(e.kind, OnepayApiErrorKind.configuration);
        expect(e.message, contains('customer.phone'));
        expect(e.message, contains('customer.email'));
      }
      expect(calls, 0);
      // The developer is told why in the debug log.
      expect(logs.join('\n'), contains('invalid PaymentRequest'));
      expect(logs.join('\n'), contains('customer.phone'));
    });

    test('maps failures to typed errors', () async {
      Future<OnepayApiErrorKind> run(
        Future<http.Response> Function(http.Request) h,
      ) =>
          _kindOf(_client(MockClient(h)).fetchPaymentOptions(transaction: _tx));

      expect(
        await run((_) async => http.Response('{}', 401)),
        OnepayApiErrorKind.unauthorized,
      );
      expect(
        await run((_) async => http.Response('oops', 503)),
        OnepayApiErrorKind.server,
      );
      expect(
        await run((_) async => http.Response('<html>', 200)),
        OnepayApiErrorKind.invalid,
      );
      expect(
        await run((_) async => http.Response('{"status":200,"data":{}}', 200)),
        OnepayApiErrorKind.invalid,
      );
      expect(
        await run(
          (_) async => http.Response('{"status":500,"message":"bad"}', 200),
        ),
        OnepayApiErrorKind.server,
      );
      expect(
        await run(
          (_) async => http.Response('{"status":400,"message":"bad"}', 200),
        ),
        OnepayApiErrorKind.configuration,
      );
      expect(
        await run((_) async => throw http.ClientException('offline')),
        OnepayApiErrorKind.network,
      );
    });

    group('HTTP 400', () {
      Future<OnepayApiException> rejected(String body) async {
        final client = _client(
          MockClient((_) async => http.Response(body, 400)),
        );
        try {
          await client.fetchPaymentOptions(transaction: _tx);
        } on OnepayApiException catch (e) {
          return e;
        }
        fail('Expected an OnepayApiException');
      }

      test('is a configuration error carrying the API reason', () async {
        final e = await rejected(
          '{"status":400,"message":"Invalid request body",'
          '"error":"reference: Ensure this field has at least 10 characters."}',
        );
        expect(e.kind, OnepayApiErrorKind.configuration);
        expect(
          e.message,
          'Invalid request body: reference: Ensure this field has at least '
          '10 characters.',
        );
        expect(e.userMessage, contains('contact the merchant'));
      });

      test('uses the message alone when there is no error detail', () async {
        final e = await rejected('{"status":400,"message":"Invalid app"}');
        expect(e.kind, OnepayApiErrorKind.configuration);
        expect(e.message, 'Invalid app');
      });

      test('still maps to configuration when the body is not JSON', () async {
        final e = await rejected('<html>Bad Request</html>');
        expect(e.kind, OnepayApiErrorKind.configuration);
        expect(e.message, contains('HTTP 400'));
      });
    });

    test('times out', () async {
      final client = OnepayHttpClient(
        environment: OnepayEnvironment.sandbox,
        appId: 'a',
        appToken: 't',
        identityHash: _identityHash,
        timeout: const Duration(milliseconds: 20),
        httpClient: MockClient((_) => Completer<http.Response>().future),
      );
      expect(
        await _kindOf(client.fetchPaymentOptions(transaction: _tx)),
        OnepayApiErrorKind.timeout,
      );
    });
  });

  group('fetchPaymentOptions', () {
    const tx = CheckoutTransaction(
      ipgTransactionId: 'SN5H1',
      clientSecret: 'ocs_TEST',
      identityHash: _identityHash,
    );

    test('verifies with the client secret', () async {
      late http.Request seen;
      final client = _client(
        MockClient((r) async {
          seen = r;
          return http.Response(_verified, 200);
        }),
      );

      final options = await client.fetchPaymentOptions(transaction: tx);

      expect(seen.method, 'POST');
      expect(seen.url.host, 'onepay-merchant-uat-v3.onepayapi.lk');
      expect(seen.url.path, '/v3/gateway/sdk/verify/');
      expect(seen.headers['Authorization'], 'Bearer ocs_TEST');
      expect(seen.headers['X-Onepay-Sdk-Identifier'], _identityHash);
      expect(seen.headers.containsKey('X-API-Key'), isFalse);
      expect(jsonDecode(seen.body), {'onepay_transaction_id': 'SN5H1'});
      expect(options.transactionStatus, 'KOKO_APPROVED');
      expect(options.providerKeys.map((k) => k.key), [
        'MASTERCARD',
        'FRIMI',
        'HELAPAY',
        'Q-PLUS',
        'KOKOPAY',
        'GPAY-LKR',
      ]);
      expect(
        options.providerKeys.first.merchantIdentifier,
        'LIVE-MPGS-SEYLAN-NON-EMERGING-LKR',
      );
    });

    test('never logs the client secret or the app token', () async {
      final lines = <String>[];
      final original = debugPrint;
      debugPrint = (m, {wrapWidth}) => lines.add(m ?? '');
      addTearDown(() => debugPrint = original);
      final client = OnepayHttpClient(
        environment: OnepayEnvironment.sandbox,
        appId: 'APP1',
        appToken: 'TOKEN1',
        identityHash: _identityHash,
        debugLogs: true,
        httpClient: MockClient((_) async => http.Response(_verified, 200)),
      );
      await client.fetchPaymentOptions(transaction: tx);
      debugPrint = original;
      expect(lines, isNotEmpty);
      expect(lines.join(), isNot(contains('TOKEN1')));
      expect(lines.join(), isNot(contains('ocs_TEST')));
    });

    test('works without merchant_identifier', () async {
      final client = _client(
        MockClient(
          (_) async => http.Response(
            '{"status":200,"data":{"transaction_status":"PENDING",'
            '"provider_keys":[{"id":7,"key":"MASTERCARD"}]}}',
            200,
          ),
        ),
      );
      final options = await client.fetchPaymentOptions(transaction: tx);
      expect(options.providerKeys.single.id, 7);
      expect(options.providerKeys.single.key, 'MASTERCARD');
    });

    test('does not keep the merchant secrets the response carries', () async {
      final client = _client(
        MockClient((_) async => http.Response(_verified, 200)),
      );
      final options = await client.fetchPaymentOptions(transaction: tx);
      final app = (options.raw['data']! as Map)['app']! as Map;
      expect(app.containsKey('app_token'), isFalse);
      expect(app.containsKey('hash_salt'), isFalse);
      expect(app['app_name'], 'OneTicket.lk');
    });

    test('a response without provider_keys is invalid', () async {
      final client = _client(
        MockClient((_) async => http.Response('{"status":200,"data":{}}', 200)),
      );
      expect(
        await _kindOf(client.fetchPaymentOptions(transaction: tx)),
        OnepayApiErrorKind.invalid,
      );
    });
  });

  test('OnepayConfig builds an HTTP client from the credentials', () {
    final config = OnepayConfig(
      appId: 'a',
      appToken: 't',
      identityHash: 'i',
      environment: OnepayEnvironment.sandbox,
    );
    expect(config.client, isA<OnepayHttpClient>());
    expect(identical(config.client, config.client), isTrue);
  });

  group('requestHostedCardPage', () {
    const tx = CheckoutTransaction(
      ipgTransactionId: 'SN5H1',
      clientSecret: 'ocs_TEST',
      identityHash: _identityHash,
    );
    const page =
        '{"msgId":"m1","responseData":{"reqid":"R-1",'
        '"paymentPageUrl":"https://pay.bancstac.example/payment-page",'
        '"expireAt":"2026-11-27T10:00:00Z"}}';

    test('asks the SDK service with the client secret', () async {
      late http.Request seen;
      final client = _client(
        MockClient((r) async {
          seen = r;
          return http.Response(page, 200);
        }),
      );

      final challenge = await client.requestHostedCardPage(
        request: _request,
        transaction: tx,
      );

      expect(
        seen.url.toString(),
        'https://plugin-be-uat-hyf8d9evcebpfzfp.southeastasia-01.azurewebsites.net/api/v1/sdk/card/hosted-page/',
      );
      expect(seen.method, 'POST');
      expect(seen.headers['Authorization'], 'Bearer ocs_TEST');
      expect(seen.headers['X-Onepay-Sdk-Identifier'], _identityHash);
      expect(jsonDecode(seen.body), isEmpty);
      expect(
        challenge.url,
        Uri.parse('https://pay.bancstac.example/payment-page'),
      );
      expect(challenge.sessionId, 'R-1');
    });

    test('production uses the live hosts', () {
      expect(
        OnepayEnvironment.production.checkoutUri('/transaction/status/'),
        Uri.parse('https://api.onepay.lk/v3/transaction/status/'),
      );
      expect(
        OnepayEnvironment.production.merchantUri('/sdk/verify/'),
        Uri.parse(
          'https://onepay-merchant.onepayapi.lk/v3/gateway/sdk/verify/',
        ),
      );
      expect(
        OnepayEnvironment.production.sdkUri('/card/charge/').host,
        'plugin-be-v2.onepay.lk',
      );
    });

    test('rejects a page url that is not https', () async {
      final client = _client(
        MockClient(
          (_) async => http.Response(
            '{"responseData":{"paymentPageUrl":"http://x.example/p"}}',
            200,
          ),
        ),
      );
      expect(
        await _kindOf(
          client.requestHostedCardPage(request: _request, transaction: tx),
        ),
        OnepayApiErrorKind.invalid,
      );
    });

    test('rejects a response without a page url', () async {
      final client = _client(
        MockClient((_) async => http.Response('{"msgId":"m"}', 200)),
      );
      expect(
        await _kindOf(
          client.requestHostedCardPage(request: _request, transaction: tx),
        ),
        OnepayApiErrorKind.invalid,
      );
    });

    test('a 504 from the service is a timeout', () async {
      final client = _client(
        MockClient((_) async => http.Response('Gateway Timeout', 504)),
      );
      expect(
        await _kindOf(
          client.requestHostedCardPage(request: _request, transaction: tx),
        ),
        OnepayApiErrorKind.timeout,
      );
    });

    test('waits longer than the service\'s own 60 s limit', () {
      fakeAsync((async) {
        final client = _client(
          MockClient((_) => Completer<http.Response>().future),
        );
        OnepayApiErrorKind? kind;
        _kindOf(
          client.requestHostedCardPage(request: _request, transaction: tx),
        ).then((k) => kind = k);

        async.elapse(const Duration(seconds: 69));
        expect(kind, isNull); // still waiting for the service's answer
        async.elapse(const Duration(seconds: 2));
        expect(kind, OnepayApiErrorKind.timeout);
      });
    });
  });

  group('chargeCard', () {
    const tx = CheckoutTransaction(
      ipgTransactionId: 'SN5H1',
      clientSecret: 'ocs_TEST',
      identityHash: _identityHash,
    );
    const visa = CardDetails(
      number: '4111111111111111',
      expiryMonth: 12,
      expiryYear: 2039,
      cvv: '123',
      holderName: 'John Doe',
    );
    const amex = CardDetails(
      number: '378282246310005',
      expiryMonth: 12,
      expiryYear: 2039,
      cvv: '1234',
    );
    const threeDs =
        '{"status":200,"data":{"acs_url":"https://acs.bank.example/3ds",'
        '"acs_creq":"eyJ0aHJlZURTU2VydmVy==","html_page":"<html/>",'
        '"card_token":"tok"}}';

    Future<(Map<String, Object?>, http.Request)> run(
      CardDetails card, {
      String response = threeDs,
    }) async {
      late http.Request seen;
      final client = _client(
        MockClient((r) async {
          seen = r;
          return http.Response(response, 200);
        }),
      );
      await client.chargeCard(
        request: _request,
        transaction: tx,
        providerId: 7,
        card: card,
        saveCard: false,
      );
      return (jsonDecode(seen.body) as Map<String, Object?>, seen);
    }

    test('posts the encrypted card to the SDK service', () async {
      final (body, req) = await run(visa);
      expect(
        req.url.toString(),
        'https://plugin-be-uat-hyf8d9evcebpfzfp.southeastasia-01.azurewebsites.net/api/v1/sdk/card/charge/',
      );
      expect(req.headers['Authorization'], 'Bearer ocs_TEST');
      expect(req.headers['X-Onepay-Sdk-Identifier'], _identityHash);
      // The SDK service adds these from the client secret.
      expect(body.containsKey('onepay_transaction_id'), isFalse);
      expect(body.containsKey('app_id'), isFalse);
      expect(body.containsKey('reference_id'), isFalse);
      expect(body['provider_id'], 7);
      expect(body['gateway_type'], 'MASTERCARD');
      expect(body['card_type'], 'MASTERCARD');
      expect(body['card_brand'], 'Visa');
      expect(body.containsKey('installment_plan_id'), isFalse);
      final browser =
          (body['device'] as Map<String, Object?>)['browserDetails']
              as Map<String, Object?>;
      expect(browser['javaScriptEnabled'], isTrue);
      expect(browser['3DSecureChallengeWindowSize'], 'FULL_SCREEN');
    });

    test('the card number and cvv never appear in the request', () async {
      final (_, req) = await run(visa);
      expect(req.body, isNot(contains('4111111111111111')));
      expect(req.body, isNot(contains('"123"')));
      expect(
        base64Decode(jsonDecode(req.body)['card'] as String),
        hasLength(256),
      );
    });

    test('other cards go to NTB-AMEX as Amex', () async {
      final (body, _) = await run(amex);
      expect(body['gateway_type'], 'NTB-AMEX');
      expect(body['card_type'], 'NTB');
      expect(body['card_brand'], 'Amex');
    });

    Future<CardChargeResult> charge(String response, {int status = 200}) {
      final client = _client(
        MockClient((_) async => http.Response(response, status)),
      );
      return client.chargeCard(
        request: _request,
        transaction: tx,
        providerId: 7,
        card: visa,
        saveCard: false,
      );
    }

    test('3-D Secure: builds a form that posts creq to the ACS', () async {
      final result = await charge(threeDs);
      final challenge = (result as ChallengeRequired).challenge;
      expect(challenge.displayHost, 'acs.bank.example');
      expect(challenge.url, isNull);
      final html = challenge.html!;
      expect(html, contains('action="https://acs.bank.example/3ds"'));
      expect(html, contains('name="creq" value="eyJ0aHJlZURTU2VydmVy=="'));
      expect(html, contains('method="POST"'));
    });

    test('3-D Secure: the form escapes what the service sends', () async {
      final result = await charge(
        r'{"data":{"acs_url":"https://acs.bank.example/p?a=1&b=2",'
        r'"acs_creq":"x\"><script>"}}',
      );
      final html = (result as ChallengeRequired).challenge.html!;
      expect(html, isNot(contains('<script>')));
      expect(html, contains('a=1&amp;b=2'));
    });

    test(
      '3-D Secure: a non-https or incomplete challenge is invalid',
      () async {
        for (final body in [
          '{"data":{"acs_url":"http://acs.example/x","acs_creq":"c"}}',
          '{"data":{"acs_url":"https://acs.example/x"}}',
          '{"data":{"acs_creq":"c"}}',
        ]) {
          expect(await _kindOf(charge(body)), OnepayApiErrorKind.invalid);
        }
      },
    );

    test('redirect_url means finished: the result is fetched next', () async {
      final result = await charge(
        '{"data":{"redirect_url":"https://merchant.example/done"}}',
      );
      expect(result, isA<ChargePending>());
    });

    test('empty data means accepted: the result arrives later', () async {
      expect(await charge('{"status":200,"data":{}}'), isA<ChargePending>());
      expect(await charge('{"status":200}'), isA<ChargePending>());
      expect(await charge('{"data":null}'), isA<ChargePending>());
    });

    test('other data fields mean the bank rejected the card', () async {
      final result = await charge(
        '{"status":400,"message":"declined","data":{"error":"X"}}',
      );
      final outcome = (result as ChargeFinished).outcome as Declined;
      expect(outcome.title, 'Card declined');
      expect(outcome.message, contains('No money was taken'));
      expect(outcome.code, 'rejected_by_bank');
    });

    test('card_payment_initiate_failed asks to recheck the card', () async {
      const body = '{"status":1003,"message":"card_payment_initiate_failed"}';
      for (final r in [await charge(body, status: 400), await charge(body)]) {
        final outcome = (r as ChargeFinished).outcome as Declined;
        expect(outcome.title, 'Check your card details');
        expect(outcome.message, contains('recheck'));
      }
    });

    test(
      'a 200 with an error status and no data is a failure, not pending',
      () async {
        final r = await charge('{"message":"invalid request","status":1001}');
        final outcome = (r as ChargeFinished).outcome as Declined;
        expect(outcome.title, 'Payment service unavailable');
      },
    );

    test('1002 merchant unsubscribed is explained', () async {
      final r = await charge(
        '{"status":1002,"message":"merchant unsubscribed service"}',
        status: 400,
      );
      final outcome = (r as ChargeFinished).outcome as Declined;
      expect(outcome.title, 'Card payments unavailable');
    });

    test('1005 authentication failed with data is a rejection', () async {
      final r = await charge(
        '{"status":1005,"message":"Authentication Failed",'
        '"data":{"error":"authentication not support"}}',
      );
      expect(
        ((r as ChargeFinished).outcome as Declined).title,
        'Card declined',
      );
    });

    test('1000 Payment Done with empty data is pending', () async {
      final r = await charge(
        '{"status":1000,"message":"Payment Done","data":{}}',
      );
      expect(r, isA<ChargePending>());
    });

    test(
      '1000 successfully created with the challenge is 3-D Secure',
      () async {
        final r = await charge(
          '{"status":1000,"message":"successfully created","data":'
          '{"html_page":"","acs_url":"https://acs.example/x","acs_creq":"c",'
          '"card_token":""}}',
        );
        expect(r, isA<ChallengeRequired>());
      },
    );

    test('any other HTTP error is a payment gateway error', () async {
      for (final status in [400, 401, 404, 500, 502]) {
        final r = await charge('{"message":"boom"}', status: status);
        final outcome = (r as ChargeFinished).outcome as Declined;
        expect(outcome.title, 'Payment service unavailable', reason: '$status');
      }
      final html = await charge('<html>Bad gateway</html>', status: 502);
      expect(
        ((html as ChargeFinished).outcome as Declined).code,
        'gateway_error',
      );
    });

    test('a gateway timeout stays a timeout', () async {
      expect(
        await _kindOf(charge('', status: 504)),
        OnepayApiErrorKind.timeout,
      );
    });

    test('no connection stays an exception', () async {
      final client = _client(
        MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(
        await _kindOf(
          client.chargeCard(
            request: _request,
            transaction: tx,
            providerId: 7,
            card: visa,
            saveCard: false,
          ),
        ),
        OnepayApiErrorKind.network,
      );
    });
  });

  group('transaction status', () {
    const tx = CheckoutTransaction(
      ipgTransactionId: 'SN5H1',
      clientSecret: 'ocs_TEST',
      identityHash: _identityHash,
    );

    String body({
      required bool status,
      String? transactionStatus,
      String? paidOn,
      num amount = 100.0,
    }) => jsonEncode({
      'status': 200,
      'message': 'Successfully get transaction status',
      'data': {
        'ipg_transaction_id': 'SN5H1',
        'currency': 'LKR',
        'amount': amount,
        'transaction_request_datetime': '2021-10-05 11:16:42',
        'status': status,
        'transaction_status': transactionStatus,
        'paid_on': paidOn,
      },
    });

    OnepayHttpClient clientFor(
      List<http.Response> answers, {
      List<http.Request>? seen,
      Duration resultWait = const Duration(milliseconds: 200),
    }) {
      var i = 0;
      return OnepayHttpClient(
        environment: OnepayEnvironment.sandbox,
        appId: 'APP1',
        appToken: 'TOKEN1',
        identityHash: _identityHash,
        resultWait: resultWait,
        pollInterval: (_) => const Duration(milliseconds: 10),
        httpClient: MockClient((r) async {
          seen?.add(r);
          return answers[i < answers.length ? i++ : answers.length - 1];
        }),
      );
    }

    Future<PaymentOutcome?> check(OnepayHttpClient c) => c.checkPaymentResult(
      request: _request,
      transaction: tx,
      paidWith: 'VISA',
    );

    test('posts app_id and the transaction id with the app token', () async {
      final seen = <http.Request>[];
      await check(
        clientFor([http.Response(body(status: false), 200)], seen: seen),
      );
      final r = seen.single;
      expect(r.method, 'POST');
      expect(
        r.url.toString(),
        'https://onepay-api-manager-uat.onepayapi.lk/v3/transaction/status/',
      );
      expect(r.headers['Authorization'], 'TOKEN1');
      expect(jsonDecode(r.body), {
        'app_id': 'APP1',
        'onepay_transaction_id': 'SN5H1',
      });
    });

    test('status true is paid, with the server receipt', () async {
      final outcome = await check(
        clientFor([
          http.Response(
            body(
              status: true,
              transactionStatus: 'SUCCESS',
              paidOn: '2021-10-05 11:20:00',
              amount: 435.26,
            ),
            200,
          ),
        ]),
      );
      final receipt = (outcome! as Paid).receipt;
      expect(receipt.reference, 'SN5H1');
      expect(receipt.amountMinor, 43526);
      expect(receipt.currency, 'LKR');
      expect(receipt.paidWith, 'VISA');
      expect(receipt.orderId, 'OT-88213456');
      expect(receipt.paidAt, DateTime(2021, 10, 5, 11, 20));
    });

    test('PENDING (and unknown or missing) status is not final', () async {
      for (final s in ['PENDING', 'CARD PENDING', 'SOMETHING NEW', null]) {
        expect(
          await check(
            clientFor([
              http.Response(body(status: false, transactionStatus: s), 200),
            ]),
          ),
          isNull,
          reason: '$s',
        );
      }
    });

    test(
      'FAILED anywhere in the text, and FRIMI_TIMED_OUT, are failures',
      () async {
        for (final s in [
          'FAILED',
          'card failed',
          'PAYMENT_FAILED_3DS',
          'FRIMI_TIMED_OUT',
        ]) {
          final outcome = await check(
            clientFor([
              http.Response(body(status: false, transactionStatus: s), 200),
            ]),
          );
          expect(outcome, isA<Declined>(), reason: s);
          expect((outcome! as Declined).code, 'failed');
        }
      },
    );

    test('paid wins over the text', () async {
      final outcome = await check(
        clientFor([
          http.Response(
            body(status: true, transactionStatus: 'REFUND INITIATED'),
            200,
          ),
        ]),
      );
      expect(outcome, isA<Paid>());
    });

    test('a body without data is invalid', () async {
      expect(
        await _kindOf(check(clientFor([http.Response('{"status":200}', 200)]))),
        OnepayApiErrorKind.invalid,
      );
    });

    test('await polls until the payment is paid', () async {
      final seen = <http.Request>[];
      final outcome = await clientFor([
        http.Response(body(status: false, transactionStatus: 'PENDING'), 200),
        http.Response(body(status: false, transactionStatus: 'PENDING'), 200),
        http.Response(body(status: true, transactionStatus: 'SUCCESS'), 200),
      ], seen: seen).awaitPaymentResult(
        request: _request,
        transaction: tx,
        paidWith: 'VISA',
      );
      expect(outcome, isA<Paid>());
      expect(seen, hasLength(3));
    });

    test('await returns the failure as soon as it is final', () async {
      final seen = <http.Request>[];
      final outcome = await clientFor([
        http.Response(body(status: false, transactionStatus: 'PENDING'), 200),
        http.Response(body(status: false, transactionStatus: 'FAILED'), 200),
      ], seen: seen).awaitPaymentResult(
        request: _request,
        transaction: tx,
        paidWith: 'VISA',
      );
      expect(outcome, isA<Declined>());
      expect(seen, hasLength(2));
    });

    test('await ends as unconfirmed when it stays pending', () async {
      final outcome = await clientFor([
        http.Response(body(status: false, transactionStatus: 'PENDING'), 200),
      ]).awaitPaymentResult(
        request: _request,
        transaction: tx,
        paidWith: 'VISA',
      );
      expect(outcome, isA<Unconfirmed>());
    });

    test('await rides out a few server errors', () async {
      final outcome = await clientFor([
        http.Response('oops', 503),
        http.Response('oops', 502),
        http.Response(body(status: true), 200),
      ]).awaitPaymentResult(
        request: _request,
        transaction: tx,
        paidWith: 'VISA',
      );
      expect(outcome, isA<Paid>());
    });

    test('await gives up after repeated server errors', () async {
      expect(
        await _kindOf(
          clientFor([http.Response('oops', 503)]).awaitPaymentResult(
            request: _request,
            transaction: tx,
            paidWith: 'VISA',
          ),
        ),
        OnepayApiErrorKind.server,
      );
    });

    test('await does not retry a rejected token', () async {
      final seen = <http.Request>[];
      expect(
        await _kindOf(
          clientFor([http.Response('{}', 401)], seen: seen).awaitPaymentResult(
            request: _request,
            transaction: tx,
            paidWith: 'VISA',
          ),
        ),
        OnepayApiErrorKind.unauthorized,
      );
      expect(seen, hasLength(1));
    });

    test('the hosted return is only a signal: its query is ignored', () async {
      final seen = <http.Request>[];
      final outcome = await clientFor([
        http.Response(body(status: false, transactionStatus: 'FAILED'), 200),
      ], seen: seen).completeHostedChallenge(
        request: _request,
        transaction: tx,
        challenge: HostedChallenge(
          sessionId: 's',
          returnUrl: Uri.parse('https://developer.onepay.lk/'),
          html: '<p/>',
        ),
        returnedUri: Uri.parse('https://developer.onepay.lk/?status=success'),
        paidWith: 'VISA',
      );
      expect(outcome, isA<Declined>());
      expect(seen, hasLength(1));
    });
  });

  group('wallets', () {
    const tx = CheckoutTransaction(
      ipgTransactionId: 'SN5H1',
      clientSecret: 'ocs_TEST',
      identityHash: _identityHash,
    );

    Future<WalletRequestResult> send(
      WalletProvider wallet,
      Future<http.Response> Function(http.Request) answer, {
      OnepayEnvironment env = OnepayEnvironment.sandbox,
      String phone = '772121315',
    }) => _client(MockClient(answer), env: env).requestWalletPayment(
      request: _request,
      transaction: tx,
      wallet: wallet,
      phoneNational: phone,
    );

    // FriMi exists in production only.
    Future<String?> problem(WalletProvider w, String body, int code) async =>
        switch (await send(
          w,
          (_) async => http.Response(body, code),
          env:
              w == WalletProvider.frimi
                  ? OnepayEnvironment.production
                  : OnepayEnvironment.sandbox,
        )) {
          WalletRequestRejected(:final title) => title,
          WalletRequestSent() => null,
        };

    test('FriMi gets the encrypted number on the live SDK service', () async {
      late http.Request seen;
      final r = await send(WalletProvider.frimi, (q) async {
        seen = q;
        return http.Response('{"status":200,"message":"Processing"}', 200);
      }, env: OnepayEnvironment.production);
      expect(r, isA<WalletRequestSent>());
      expect(seen.url.toString(), 'https://sdk.test/api/v1/sdk/wallet/frimi/');
      expect(seen.headers['Authorization'], 'Bearer ocs_TEST');
      expect(seen.headers['X-Onepay-Sdk-Identifier'], _identityHash);
      final body = jsonDecode(seen.body) as Map<String, Object?>;
      expect(body.keys, {'phone_number'});
      expect(base64Decode(body['phone_number']! as String), hasLength(256));
    });

    test('FriMi is never called from the sandbox', () async {
      final r = await send(
        WalletProvider.frimi,
        (_) async => fail('must not be called'),
        env: OnepayEnvironment.sandbox,
      );
      expect((r as WalletRequestRejected).title, "FriMi can't be used here");
    });

    test('Qplus gets the plain ten-digit number; 201 is success', () async {
      late http.Request seen;
      final r = await send(WalletProvider.qplus, (q) async {
        seen = q;
        return http.Response(
          '{"status":201,"message":"Created","data":{"amount":"50.00",'
          '"status":true,"onepay_transaction_id":"SN5H1"}}',
          201,
        );
      });
      expect(r, isA<WalletRequestSent>());
      expect(
        seen.url.toString(),
        'https://plugin-be-uat-hyf8d9evcebpfzfp.southeastasia-01.azurewebsites.net/api/v1/sdk/wallet/qplus/',
      );
      expect(seen.headers['Authorization'], 'Bearer ocs_TEST');
      expect(seen.headers['X-Onepay-Sdk-Identifier'], _identityHash);
      expect(jsonDecode(seen.body), {'phone_number': '0772121315'});
    });

    test('the number always has exactly one leading zero', () async {
      for (final typed in ['772121315', '0772121315']) {
        late http.Request seen;
        await send(WalletProvider.qplus, (q) async {
          seen = q;
          return http.Response('{"status":201}', 201);
        }, phone: typed);
        expect((jsonDecode(seen.body) as Map)['phone_number'], '0772121315');
      }
    });

    test('FriMi errors arrive with HTTP 200', () async {
      const w = WalletProvider.frimi;
      expect(
        await problem(
          w,
          '{"status":500,"message":"Internal server error"}',
          200,
        ),
        'FriMi is unavailable right now',
      );
      expect(
        await problem(
          w,
          '{"status":400,"message":"Invalid request",'
          '"data":{"non_field_errors":["Invalid phone number"]}}',
          200,
        ),
        'Check your mobile number',
      );
      expect(
        await problem(
          w,
          '{"status":400,"message":"Invalid request","data":'
          '{"non_field_errors":["Failed to decrypt card data: x"]}}',
          200,
        ),
        "FriMi can't be used here",
      );
      expect(
        await problem(
          w,
          '{"status":400,"message":"onepay transaction not found for given id"}',
          200,
        ),
        "FriMi can't be used here",
      );
    });

    test('Qplus errors', () async {
      const w = WalletProvider.qplus;
      expect(
        await problem(w, '{"status":400,"message":"Bad Request"}', 400),
        'Check your mobile number',
      );
      expect(
        await problem(
          w,
          '{"status":400,"message":"The Q+ service is inactive for the mobile '
          'number: 0772121315"}',
          400,
        ),
        'Number not active on Qplus',
      );
      expect(
        await problem(w, '{"timeStamp":"t","errors":"x"}', 500),
        'Qplus is unavailable right now',
      );
      expect(
        await problem(
          w,
          '{"status":400,"message":"Your ipg transaction already completed '
          'successfully"}',
          400,
        ),
        isNull,
        reason: 'paid already: the status check reports it',
      );
    });

    test('a timeout may have been sent, so the sheet waits', () async {
      expect(await problem(WalletProvider.qplus, 'x', 504), isNull);
    });

    test('offline is thrown; HelaPay is not available yet', () async {
      expect(
        await _kindOf(
          send(
            WalletProvider.qplus,
            (_) async => throw http.ClientException('offline'),
          ),
        ),
        OnepayApiErrorKind.network,
      );
      expect(
        await problem(WalletProvider.helapay, '{}', 200),
        "HelaPay can't be used here",
      );
    });

    test('the phone number is never logged', () async {
      final lines = <String>[];
      final original = debugPrint;
      debugPrint = (m, {wrapWidth}) => lines.add(m ?? '');
      addTearDown(() => debugPrint = original);
      await problem(
        WalletProvider.qplus,
        '{"status":201,"data":{"phone_number":"0772121315"}}',
        201,
      );
      debugPrint = original;
      expect(lines, isNotEmpty);
      expect(lines.join(), isNot(contains('772121315')));
    });

    /// Answers the status call with each text in turn (the last one repeats);
    /// null is a server error. Returns the outcome and the seconds it took.
    (PaymentOutcome?, int) approve(WalletProvider wallet, List<String?> texts) {
      PaymentOutcome? outcome;
      var seconds = 0;
      fakeAsync((async) {
        var i = 0;
        final client = _client(
          MockClient((_) async {
            final text = texts[i < texts.length - 1 ? i++ : texts.length - 1];
            if (text == null) return http.Response('x', 503);
            return http.Response(
              jsonEncode({
                'status': 200,
                'data': {
                  'ipg_transaction_id': 'SN5H1',
                  'status': text.endsWith('SUCCESS'),
                  'transaction_status': text,
                },
              }),
              200,
            );
          }),
        );
        client
            .awaitWalletApproval(
              request: _request,
              transaction: tx,
              wallet: wallet,
              paidWith: 'w',
              timeout: const Duration(minutes: 2),
            )
            .then((o) => outcome = o);
        while (outcome == null && seconds < 300) {
          async.elapse(const Duration(seconds: 1));
          seconds++;
        }
      });
      return (outcome, seconds);
    }

    test('approval is read from the wallet status', () {
      expect(
        approve(WalletProvider.frimi, ['PENDING', 'FRIMI_SUCCESS']).$1,
        isA<Paid>(),
      );
      expect(
        approve(WalletProvider.qplus, [
          'Q_PLUS_TRANSACTION_INITIATED',
          'Q_PLUS_SUCCESS',
        ]).$1,
        isA<Paid>(),
      );
      for (final (w, text, title) in [
        (WalletProvider.frimi, 'FRIMI_FAILED', 'FriMi payment not completed'),
        (WalletProvider.frimi, 'FRIMI_TIMED_OUT', 'FriMi request timed out'),
        (WalletProvider.qplus, 'Q_PLUS_FAILED', 'Qplus payment not completed'),
      ]) {
        final outcome = approve(w, ['PENDING', text]).$1;
        expect((outcome! as Declined).title, title);
      }
    });

    test('an earlier card failure does not end a wallet payment', () {
      final (outcome, _) = approve(WalletProvider.frimi, [
        'MPGS_FAILED',
        'MPGS_FAILED',
        'FRIMI_SUCCESS',
      ]);
      expect(outcome, isA<Paid>());
    });

    test('unconfirmed right after two minutes of pending', () {
      final (outcome, seconds) = approve(WalletProvider.frimi, ['PENDING']);
      expect(outcome, isA<Unconfirmed>());
      expect(seconds, inInclusiveRange(120, 121));
    });

    test('server errors do not end the wait early', () {
      final (outcome, _) = approve(WalletProvider.qplus, [
        for (var i = 0; i < 10; i++) null,
        'Q_PLUS_SUCCESS',
      ]);
      expect(outcome, isA<Paid>());
      final (down, seconds) = approve(WalletProvider.qplus, [null]);
      expect(down, isA<Unconfirmed>());
      expect(seconds, lessThan(150));
    });
  });
}
