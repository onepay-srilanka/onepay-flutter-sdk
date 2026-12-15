import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/controller/payment_controller.dart';
import 'package:onepay_ipg/src/platform/native_wallet.dart';
import 'package:onepay_ipg/src/features.dart';

/// Made by the merchant's server; the plugin forwards it as given.
const _identityHash =
    'fedcba0987654321fedcba0987654321fedcba0987654321fedcba0987654321';

const _request = PaymentRequest(
  merchantName: 'OneTicket.lk',
  orderId: 'OT-88213456',
  amountMinor: 202010,
  customer: CustomerInfo(
    firstName: 'Nimal',
    lastName: 'Perera',
    phone: '+94771234567',
    email: 'nimal@example.com',
  ),
);

const _tx = CheckoutTransaction(
  ipgTransactionId: 'SN5H1',
  clientSecret: 'ocs_TEST',
  identityHash: _identityHash,
);

const _setup = GooglePaySetup(
  providerId: '6',
  gatewayMerchantId: 'TESTSEYLANLKR',
  merchantId: 'BCR2DN4TEST',
  merchantName: 'Shop',
);

const _token =
    '{"signature":"SIG","protocolVersion":"ECv2","signedMessage":"SECRET-MSG"}';

String _paymentData({bool assurance = true, String? token = _token}) =>
    jsonEncode({
      'apiVersion': 2,
      'apiVersionMinor': 0,
      'paymentMethodData': {
        'type': 'CARD',
        'description': 'Visa •••• 1234',
        'info': {
          'cardNetwork': 'VISA',
          'cardDetails': '1234',
          if (assurance)
            'assuranceDetails': {
              'accountVerified': true,
              'cardHolderAuthenticated': false,
            },
        },
        'tokenizationData': {
          'type': 'PAYMENT_GATEWAY',
          if (token != null) 'token': token,
        },
      },
    });

OnepayHttpClient _client(MockClient mock, {bool logs = false}) =>
    OnepayHttpClient(
      environment: OnepayEnvironment.sandbox,
      appId: 'APP1',
      appToken: 'TOKEN1',
      identityHash: _identityHash,
      httpClient: mock,
      debugLogs: logs,
    );

Future<CardChargeResult> _charge(
  OnepayHttpClient client, {
  String? paymentData,
}) => client.chargeGooglePay(
  request: _request,
  transaction: _tx,
  setup: _setup,
  paymentDataJson: paymentData ?? _paymentData(),
  paidWith: 'Google Pay',
);

MockClient _answer(String body, [int code = 200]) =>
    MockClient((_) async => http.Response(body, code));

void main() {
  // These tests cover Google Pay, which a release may still have turned off.
  setUpAll(() => OnepayFeatures.googlePay = true);
  tearDownAll(() => OnepayFeatures.googlePay = false);

  group('GooglePaySetup', () {
    test('reads the verify answer', () {
      final setup =
          GooglePaySetup.fromJson({
            'provider_id': '6',
            'gateway': 'mpgs',
            'gateway_merchant_id': 'TESTSEYLANLKR',
            'merchant_name': 'Shop',
            'environment': 'PRODUCTION',
          })!;
      expect(setup.providerId, '6');
      expect(setup.gatewayMerchantId, 'TESTSEYLANLKR');
      expect(setup.production, isTrue);
      // The merchant's Google merchant id comes from OnepayConfig.
      expect(setup.merchantId, isNull);
      expect(setup.withMerchantId('BCR2DN4TEST').merchantId, 'BCR2DN4TEST');
    });

    test('missing or unusable values hide Google Pay', () {
      final base = {
        'provider_id': '6',
        'gateway_merchant_id': 'MID',
        'environment': 'TEST',
      };
      expect(GooglePaySetup.fromJson(base), isNotNull);
      expect(GooglePaySetup.fromJson(null), isNull);
      expect(GooglePaySetup.fromJson({...base, 'provider_id': null}), isNull);
      expect(
        GooglePaySetup.fromJson({...base, 'gateway_merchant_id': ' '}),
        isNull,
      );
    });

    test('comes from the verify call', () async {
      final client = _client(
        _answer(
          '{"status":200,"data":{"provider_keys":[{"id":6,"key":"GPAY-LKR"}],'
          '"google_pay":{"provider_id":"6","gateway":"mpgs",'
          '"gateway_merchant_id":"TESTSEYLANLKR",'
          '"merchant_name":"Shop","environment":"TEST"}}}',
        ),
      );
      final options = await client.fetchPaymentOptions(transaction: _tx);
      expect(options.googlePay?.gatewayMerchantId, 'TESTSEYLANLKR');
      expect(options.googlePay?.production, isFalse);
    });
  });

  group('GooglePayRequests', () {
    test('builds the same payment request as the web gateway', () {
      final json = jsonDecode(
        GooglePayRequests.paymentData(
          _setup,
          amountMinor: 202010,
          currency: 'LKR',
        ),
      );
      expect(json, {
        'apiVersion': 2,
        'apiVersionMinor': 0,
        'allowedPaymentMethods': [
          {
            'type': 'CARD',
            'parameters': {
              'allowedAuthMethods': ['PAN_ONLY', 'CRYPTOGRAM_3DS'],
              'allowedCardNetworks': ['VISA', 'MASTERCARD'],
              'assuranceDetailsRequired': true,
            },
            'tokenizationSpecification': {
              'type': 'PAYMENT_GATEWAY',
              'parameters': {
                'gateway': 'mpgs',
                'gatewayMerchantId': 'TESTSEYLANLKR',
              },
            },
          },
        ],
        'merchantInfo': {'merchantName': 'Shop', 'merchantId': 'BCR2DN4TEST'},
        'transactionInfo': {
          'totalPriceStatus': 'FINAL',
          'totalPrice': '2020.10',
          'currencyCode': 'LKR',
          'countryCode': 'LK',
        },
      });
    });

    test('leaves out the merchant id when there is none (TEST)', () {
      const test = GooglePaySetup(
        providerId: '6',
        gatewayMerchantId: 'MID',
        merchantName: 'Shop',
      );
      final json =
          jsonDecode(
                GooglePayRequests.paymentData(
                  test,
                  amountMinor: 10005,
                  currency: 'LKR',
                ),
              )
              as Map;
      expect(json['merchantInfo'], {'merchantName': 'Shop'});
      expect((json['transactionInfo'] as Map)['totalPrice'], '100.05');
    });

    test('the readiness check carries no payment details', () {
      final json = jsonDecode(GooglePayRequests.isReadyToPay()) as Map;
      final method = (json['allowedPaymentMethods'] as List).single as Map;
      expect(method.containsKey('tokenizationSpecification'), isFalse);
    });
  });

  group('chargeGooglePay', () {
    test('posts the token to the card service and never logs it', () async {
      late http.Request seen;
      final lines = <String>[];
      final original = debugPrint;
      debugPrint = (m, {wrapWidth}) => lines.add(m ?? '');
      addTearDown(() => debugPrint = original);

      final result = await _charge(
        _client(
          MockClient((r) async {
            seen = r;
            return http.Response(
              '{"status":"0","message":"payment successful"}',
              200,
            );
          }),
          logs: true,
        ),
      );
      debugPrint = original;

      expect(result, isA<ChargePending>());
      expect(seen.method, 'POST');
      expect(
        seen.url.toString(),
        'https://plugin-be-uat-hyf8d9evcebpfzfp.southeastasia-01.azurewebsites.net/api/v1/sdk/google-pay/',
      );
      expect(seen.headers['Authorization'], 'Bearer ocs_TEST');
      expect(seen.headers['X-Onepay-Sdk-Identifier'], _identityHash);
      expect(jsonDecode(seen.body), {
        'provider_id': '6',
        'token': _token,
        'card_network': 'VISA',
        'card_last4': '1234',
        'assurance_details': {
          'accountVerified': true,
          'cardHolderAuthenticated': false,
        },
      });
      expect(lines, isNotEmpty);
      expect(lines.join(), isNot(contains('SECRET-MSG')));
    });

    test('leaves out assurance details Google did not send', () async {
      late http.Request seen;
      await _charge(
        _client(
          MockClient((r) async {
            seen = r;
            return http.Response('{"status":"0"}', 200);
          }),
        ),
        paymentData: _paymentData(assurance: false),
      );
      expect(
        (jsonDecode(seen.body) as Map).containsKey('assurance_details'),
        isFalse,
      );
    });

    test('3ds_pending opens the bank page', () async {
      final result = await _charge(
        _client(
          _answer(
            '{"status":"3ds_pending","data":{"html_page":"<html/>",'
            '"acs_url":"https://acs.bank.example/3ds","acs_creq":"CREQ=="}}',
          ),
        ),
      );
      final challenge = (result as ChallengeRequired).challenge;
      expect(challenge.displayHost, 'acs.bank.example');
      expect(challenge.html, contains('CREQ=='));
    });

    test('a 3-D Secure page that is not https is refused', () async {
      expect(
        _charge(
          _client(
            _answer(
              '{"status":"3ds_pending","data":'
              '{"acs_url":"http://acs.bank.example","acs_creq":"C"}}',
            ),
          ),
        ),
        throwsA(isA<OnepayApiException>()),
      );
    });

    test('a decline says no money was taken', () async {
      final result = await _charge(
        _client(_answer('{"status":"1005","message":"payment declined"}')),
      );
      final outcome = (result as ChargeFinished).outcome as Declined;
      expect(outcome.title, 'Google Pay payment declined');
      expect(outcome.message, contains('No money was taken'));
    });

    test('service errors are "payment service unavailable"', () async {
      for (final (body, code) in [
        ('{"status":"1002","message":"transaction not found"}', 400),
        ('{"status":"1003","message":"provider not found"}', 400),
        ('{"status":"1004","message":"internal_server_error"}', 500),
        ('{"status":"1001","message":"invalid request"}', 200),
      ]) {
        final result = await _charge(_client(_answer(body, code)));
        final outcome = (result as ChargeFinished).outcome as Declined;
        expect(outcome.title, 'Payment service unavailable', reason: body);
      }
    });

    test('no answer in time waits for the result instead', () {
      fakeAsync((async) {
        CardChargeResult? result;
        _charge(
          _client(MockClient((_) => Completer<http.Response>().future)),
        ).then((r) => result = r);
        async.elapse(OnepayHttpClient.cardRequestTimeout);
        async.flushMicrotasks();
        expect(result, isA<ChargePending>());
      });
    });

    test('no connection is an error, not a payment', () async {
      final client = _client(
        MockClient((_) async => throw http.ClientException('offline')),
      );
      expect(_charge(client), throwsA(isA<OnepayApiException>()));
    });

    test('payment data without a token is refused before sending', () async {
      var sent = false;
      final client = _client(
        MockClient((_) async {
          sent = true;
          return http.Response('{}', 200);
        }),
      );
      for (final data in [_paymentData(token: null), '{', '[]']) {
        await expectLater(
          _charge(client, paymentData: data),
          throwsA(
            isA<OnepayApiException>().having(
              (e) => e.kind,
              'kind',
              OnepayApiErrorKind.invalid,
            ),
          ),
        );
      }
      expect(sent, isFalse);
    });
  });

  group('OnepayConfig', () {
    test('Google Pay is off unless asked for', () {
      expect(OnepayConfig(client: FakeOnepayClient()).nativeWallet, isNull);
      expect(
        OnepayConfig(client: FakeOnepayClient(), googlePay: true).nativeWallet,
        isA<PlatformNativeWallet>(),
      );
      final fake = FakeNativeWallet();
      expect(
        OnepayConfig(
          client: FakeOnepayClient(),
          nativeWallet: fake,
        ).nativeWallet,
        same(fake),
      );
    });
  });

  group('controller', () {
    PaymentController make(
      FakeOnepayClient client, {
      NativeWallet? native,
      String? merchantId,
    }) => PaymentController(
      request: _request,
      config: OnepayConfig(
        client: client,
        nativeWallet: native ?? FakeNativeWallet(),
        googlePayMerchantId: merchantId,
        debugLogs: false,
      ),
    );

    const live = GooglePaySetup(
      providerId: '6',
      gatewayMerchantId: 'LIVEMID',
      merchantName: 'Shop',
      production: true,
    );

    test('the button needs the backend setup and a ready device', () {
      fakeAsync((async) {
        final shown = make(FakeOnepayClient())..init();
        final notReady = make(
          FakeOnepayClient(),
          native: FakeNativeWallet(ready: false),
        )..init();
        final noKey = make(FakeOnepayClient(providerKeys: ['MASTERCARD']))
          ..init();
        async.flushMicrotasks();
        expect(shown.nativeWalletShown, isTrue);
        expect(notReady.nativeWalletShown, isFalse);
        expect(noKey.nativeWalletShown, isFalse);
        for (final c in [shown, notReady, noKey]) {
          c.dispose();
        }
      });
    });

    test('the device is asked in the backend\'s environment', () {
      fakeAsync((async) {
        final wallet = _RecordingWallet();
        final c = make(FakeOnepayClient(), native: wallet)..init();
        async.flushMicrotasks();
        expect(wallet.readyChecks.single, FakeOnepayClient.sampleGooglePay);
        c.payWithNativeWallet();
        async.elapse(const Duration(seconds: 1));
        expect(wallet.requested.single, (
          FakeOnepayClient.sampleGooglePay,
          _request.amountMinor,
          'LKR',
        ));
        c.dispose();
      });
    });

    test('live payments use the merchant\'s Google merchant id', () {
      fakeAsync((async) {
        final wallet = _RecordingWallet();
        final c = make(
          FakeOnepayClient()..googlePaySetup = live,
          native: wallet,
          merchantId: ' BCR2DN4MERCHANT ',
        )..init();
        async.flushMicrotasks();
        expect(c.nativeWalletShown, isTrue);
        c.payWithNativeWallet();
        async.elapse(const Duration(seconds: 1));
        final (setup, _, _) = wallet.requested.single;
        expect(setup, live.withMerchantId('BCR2DN4MERCHANT'));
        c.dispose();
      });
    });

    test('live payments without a Google merchant id hide the button', () {
      fakeAsync((async) {
        final wallet = _RecordingWallet();
        final c = make(
          FakeOnepayClient()..googlePaySetup = live,
          native: wallet,
          merchantId: ' ',
        )..init();
        async.flushMicrotasks();
        expect(c.methodsReady, isTrue);
        expect(c.nativeWalletShown, isFalse);
        expect(wallet.readyChecks, isEmpty);
        c.payWithNativeWallet();
        async.elapse(const Duration(seconds: 1));
        expect(wallet.requested, isEmpty);
        c.dispose();
      });
    });

    test('sandbox payments don\'t need a Google merchant id', () {
      fakeAsync((async) {
        final wallet = _RecordingWallet();
        final c = make(FakeOnepayClient(), native: wallet)..init();
        async.flushMicrotasks();
        expect(c.nativeWalletShown, isTrue);
        expect(wallet.readyChecks.single.merchantId, isNull);
        c.dispose();
      });
    });

    test('a slow device check does not hold up the methods', () {
      fakeAsync((async) {
        final c = make(FakeOnepayClient(), native: _HangingWallet())..init();
        async.elapse(PaymentController.nativeWalletCheckTimeout);
        expect(c.methodsReady, isTrue);
        expect(c.nativeWalletShown, isFalse);
        c.dispose();
      });
    });

    test('3-D Secure opens the bank page; cancelling returns to methods', () {
      fakeAsync((async) {
        final client = FakeOnepayClient()..googlePayChallenge = true;
        final c = make(client)..init();
        async.flushMicrotasks();
        c.payWithNativeWallet();
        async.elapse(const Duration(seconds: 4));
        expect(c.step, PaymentStep.hosted);
        expect(c.challenge?.displayHost, 'acs.samplebank.lk');
        c.cancelHosted();
        expect(c.step, PaymentStep.methods);
        c.dispose();
      });
    });

    test('a decline offers the other payment options', () {
      fakeAsync((async) {
        final c = make(FakeOnepayClient(outcomeSuccess: false))..init();
        async.flushMicrotasks();
        c.payWithNativeWallet();
        async.elapse(const Duration(seconds: 4));
        expect(c.step, PaymentStep.failed);
        expect(c.retryStep, PaymentStep.methods);
        c.dispose();
      });
    });

    test('closing the Google Pay sheet changes nothing', () {
      fakeAsync((async) {
        final c = make(
          FakeOnepayClient(),
          native: FakeNativeWallet(outcome: const NativeWalletCancelled()),
        )..init();
        async.flushMicrotasks();
        c.payWithNativeWallet();
        async.elapse(const Duration(seconds: 1));
        expect(c.step, PaymentStep.methods);
        expect(c.busy, isFalse);
        c.dispose();
      });
    });
  });
}

class _RecordingWallet implements NativeWallet {
  final readyChecks = <GooglePaySetup>[];
  final requested = <(GooglePaySetup, int, String)>[];

  @override
  String get label => 'Google Pay';

  @override
  Future<bool> isReady(GooglePaySetup setup) async {
    readyChecks.add(setup);
    return true;
  }

  @override
  Future<NativeWalletOutcome> request(
    GooglePaySetup setup, {
    required int amountMinor,
    required String currency,
  }) async {
    requested.add((setup, amountMinor, currency));
    return const NativeWalletCancelled();
  }
}

class _HangingWallet implements NativeWallet {
  @override
  String get label => 'Google Pay';

  @override
  Future<bool> isReady(GooglePaySetup setup) => Completer<bool>().future;

  @override
  Future<NativeWalletOutcome> request(
    GooglePaySetup setup, {
    required int amountMinor,
    required String currency,
  }) => Completer<NativeWalletOutcome>().future;
}
