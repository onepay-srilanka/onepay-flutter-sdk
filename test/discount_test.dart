import 'dart:async';
import 'dart:convert';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/api/discount.dart';
import 'package:onepay_ipg/src/controller/payment_controller.dart';
import 'package:onepay_ipg/src/ui/screens/hosted_screen.dart';

import 'test_fonts.dart';

/// Made by the merchant's server; the plugin forwards it as given.
const _identityHash =
    'fedcba0987654321fedcba0987654321fedcba0987654321fedcba0987654321';

const _request = PaymentRequest(
  merchantName: 'OneTicket.lk',
  orderId: 'OT-88213456',
  amountMinor: 202000,
  customer: CustomerInfo(
    firstName: 'Nimal',
    lastName: 'Perera',
    phone: '+94771234567',
    email: 'nimal@example.com',
  ),
);
const _tx = CheckoutTransaction(ipgTransactionId: 'TX 1');
const _timeout = OnepayApiException(OnepayApiErrorKind.timeout, 'Fake.');
const _refused = OnepayApiException(
  OnepayApiErrorKind.configuration,
  'Fake.',
  httpStatus: 400,
);

const _listBody = '''
{"status":200,"message":"ok","data":[
 {"bank_id":1,"bank_name":"Sample Bank","bank_official_name":"Sample Bank PLC",
  "bank_logo":"https://cdn.example/l.png","discount_id":"D1","discount_percentage":10,
  "amount_before_discount":1000,"amount_after_discount":900,
  "bins":["411111"],"card_type":"CREDIT","payment_method":"VISA"},
 {"bank_id":2,"bank_name":"","bank_official_name":"Harbour Bank PLC","bank_logo":"http://x/l.png",
  "discount_id":7,"discount_percentage":"12.5","amount_before_discount":"1000.00",
  "amount_after_discount":"875.00","bins":[52345678],"card_type":"DEBIT","payment_method":"MASTERCARD"},
 {"bank_name":"No id","discount_percentage":10}]}''';

void main() {
  setUpAll(loadTestFonts);

  group('HTTP client', () {
    late http.Request seen;
    OnepayHttpClient client(String body, {int status = 200}) =>
        OnepayHttpClient(
          environment: OnepayEnvironment.sandbox,
          appId: 'APP1',
          appToken: 'TOKEN1',
          identityHash: _identityHash,
          debugLogs: false,
          httpClient: MockClient((r) async {
            seen = r;
            return http.Response(body, status);
          }),
        );
    void expectPublicGet(String path, Map<String, String> query) {
      expect(seen.method, 'GET');
      expect(seen.url.host, 'onepay-merchant-uat-v3.onepayapi.lk');
      expect(seen.url.path, path);
      expect(seen.url.queryParameters, query);
      expect(
        seen.headers.keys.map((k) => k.toLowerCase()),
        isNot(contains('authorization')),
      );
    }

    test('lists the eligible discounts', () async {
      final list = await client(
        _listBody,
      ).fetchDiscounts(request: _request, transaction: _tx);
      expectPublicGet('/v3/gateway/transaction/discount/banks/', {
        'id': 'TX 1',
      });
      expect(list, hasLength(2));
      expect(list[0].discountId, 'D1');
      expect(list[0].amountBeforeMinor, 100000);
      expect(list[0].amountAfterMinor, 90000);
      expect(list[0].percentLabel, '10');
      expect(list[0].cardLabel, 'Visa credit card');
      expect(list[0].bankLogo, Uri.parse('https://cdn.example/l.png'));
      expect(list[1].discountId, '7');
      expect(list[1].bankName, 'Harbour Bank PLC');
      expect(list[1].initials, 'HB');
      expect(list[1].percentLabel, '12.5');
      expect(list[1].amountAfterMinor, 87500);
      expect(list[1].bins, ['52345678']);
      expect(list[1].cardLabel, 'Mastercard debit card');
      expect(list[1].bankLogo, isNull, reason: 'only https logos are loaded');
    });

    test('applies a discount and reads the new total', () async {
      final applied = await client(
        '{"status":200,"data":{"discount_id":"D1","discount_percentage":"10",'
        '"total_payable_amount":900,"discount_amount":100,'
        '"bank_bins":["411111","52345678"]}}',
      ).applyDiscount(
        request: _request,
        transaction: _tx,
        discount:
            CardDiscount.listFromResponse(
              jsonDecode(_listBody) as Map<String, Object?>,
            ).first,
      );
      expectPublicGet('/v3/gateway/transaction/discount/apply/', {
        'transaction_id': 'TX 1',
        'discount_id': 'D1',
      });
      expect(applied.totalPayableMinor, 90000);
      expect(applied.discountMinor, 10000);
      expect(applied.percentage, 10);
      expect(applied.bins, ['411111', '52345678']);
    });

    test('resets the discount and reads the full total', () async {
      final total = await client(
        '{"status":200,"data":{"onepay_transaction_id":"TX 1",'
        '"request_amount":"1000","total_payable_amount":1000,'
        '"is_discount":false,"charge":"0","net_amount":"1000"}}',
      ).resetDiscount(request: _request, transaction: _tx);
      expectPublicGet('/v3/gateway/transaction/discount/reset/', {
        'transaction_id': 'TX 1',
      });
      expect(total, 100000);
    });

    test('a reset that leaves the discount on is an error', () async {
      await expectLater(
        client(
          '{"status":200,"data":{"total_payable_amount":900,"is_discount":true}}',
        ).resetDiscount(request: _request, transaction: _tx),
        throwsA(isA<OnepayApiException>()),
      );
    });

    test('reads is_eligible_for_discount from the verify response', () async {
      Future<bool> eligible(String field) async =>
          (await client(
            '{"status":200,"data":{"provider_keys":[]$field}}',
          ).fetchPaymentOptions(transaction: _tx)).eligibleForDiscount;
      expect(await eligible(',"is_eligible_for_discount":true'), isTrue);
      expect(await eligible(',"is_eligible_for_discount":false'), isFalse);
      expect(await eligible(''), isFalse);
      // Only the value inside `data` counts.
      expect(
        await eligible('},"is_eligible_for_discount":true,"x":{'),
        isFalse,
      );
    });
  });

  test('the demo bank page asks for the discounted total', () async {
    final client = FakeOnepayClient(
      cardDiscounts: true,
      networkDelay: Duration.zero,
    );
    Future<String> page() async {
      final result = await client.chargeCard(
        request: _request,
        transaction: _tx,
        providerId: 1,
        card: const CardDetails(
          number: '4242424242424242',
          expiryMonth: 12,
          expiryYear: 2030,
          cvv: '123',
        ),
        saveCard: false,
      );
      return (result as ChallengeRequired).challenge.html!;
    }

    expect(await page(), contains('LKR 2020.00'));
    final offers = await client.fetchDiscounts(
      request: _request,
      transaction: _tx,
    );
    await client.applyDiscount(
      request: _request,
      transaction: _tx,
      discount: offers.first,
    );
    expect(await page(), contains('LKR 1717.00'));
    await client.resetDiscount(request: _request, transaction: _tx);
    expect(await page(), contains('LKR 2020.00'));
  });

  test('matches the typed card against 6 and 8 digit ranges', () {
    const bins = ['411111', '52345678'];
    DiscountCardMatch m(String n) => matchDiscountCard(n, bins);
    expect(m('9999'), DiscountCardMatch.unchecked);
    expect(m('4111 11'), DiscountCardMatch.matches);
    expect(m('5234 56'), DiscountCardMatch.unchecked);
    expect(m('5234 5678'), DiscountCardMatch.matches);
    expect(m('5234 5679'), DiscountCardMatch.mismatch);
    expect(m('4242 42'), DiscountCardMatch.mismatch);
    expect(
      matchDiscountCard('4242424242', const []),
      DiscountCardMatch.unchecked,
    );
  });

  group('controller', () {
    void run(
      FakeOnepayClient client,
      void Function(PaymentController c, void Function() settle) body,
    ) {
      fakeAsync((async) {
        void settle() => async.elapse(const Duration(seconds: 2));
        final c = PaymentController(
          request: _request,
          config: OnepayConfig(
            client: client,
            nativeWallet: FakeNativeWallet(),
            successAutoCloseDelay: null,
          ),
        )..init();
        settle();
        body(c, settle);
        c.dispose();
      });
    }

    void apply(PaymentController c, void Function() settle, [int i = 0]) {
      c.openDiscounts();
      c.chooseDiscount(c.discounts[i]);
      settle();
    }

    void fill(PaymentController c, String number) =>
        c
          ..setCardNumber(number)
          ..setExpiry('12 / 40')
          ..setCvv('123')
          ..setHolderName('Nimal Perera');

    test('not eligible: no discounts are fetched or offered', () {
      final client = FakeOnepayClient();
      run(client, (c, _) {
        expect(c.discountsOffered, isFalse);
        expect(client.discountCalls, isEmpty);
        c.openDiscounts();
        expect(c.step, PaymentStep.methods);
      });
    });

    test('PAYCORP never offers discounts', () {
      final client = FakeOnepayClient(
        cardDiscounts: true,
        providerKeys: ['PAYCORP'],
      );
      run(client, (c, _) {
        expect(c.discountsOffered, isFalse);
        expect(client.discountCalls, isEmpty);
      });
    });

    test('apply opens the card form; remove resets and keeps the card', () {
      final client = FakeOnepayClient(cardDiscounts: true);
      run(client, (c, settle) {
        expect(c.topDiscountPercent, '15');
        apply(c, settle);
        expect(c.step, PaymentStep.card);
        expect(c.payableMinor, 171700);
        expect(c.savedMinor, 30300);

        fill(c, '5555 5555 5555 4444');
        expect(c.cardComplete, isTrue);
        expect(c.cardMatch, DiscountCardMatch.mismatch);
        expect(c.canPayCard, isFalse);
        c.submitCard();
        expect(c.step, PaymentStep.card);

        c.removeDiscount();
        expect(c.resettingDiscount, isTrue);
        expect(c.canPayCard, isFalse);
        settle();
        expect(c.step, PaymentStep.card);
        expect(c.hasDiscount, isFalse);
        expect(c.payableMinor, 202000);
        expect(c.cardNumber, '5555 5555 5555 4444');
        expect(c.canPayCard, isTrue);
        expect(client.discountCalls, ['list', 'apply sample', 'reset']);
      });
    });

    test('another offer resets the first one before it is applied', () {
      final client = FakeOnepayClient(cardDiscounts: true);
      run(client, (c, settle) {
        apply(c, settle);
        c.back();
        expect(c.step, PaymentStep.discounts);
        expect(c.hasDiscount, isTrue);
        c.chooseDiscount(c.discounts[1]);
        c.chooseDiscount(c.discounts[2]); // ignored while busy
        settle();
        expect(c.offer?.discountId, 'harbour');
        expect(c.payableMinor, 181800);
        expect(client.discountCalls.skip(1), [
          'apply sample',
          'reset',
          'apply harbour',
        ]);
      });
    });

    test('choosing the applied offer again calls nothing', () {
      final client = FakeOnepayClient(cardDiscounts: true);
      run(client, (c, settle) {
        apply(c, settle);
        c.back();
        c.chooseDiscount(c.discounts[0]);
        expect(c.step, PaymentStep.card);
        expect(client.discountCalls, ['list', 'apply sample']);
      });
    });

    test('back to the payment options resets first', () {
      final client = FakeOnepayClient(cardDiscounts: true);
      run(client, (c, settle) {
        apply(c, settle);
        c.back();
        c.back();
        expect(c.step, PaymentStep.discounts);
        settle();
        expect(c.step, PaymentStep.methods);
        expect(c.payableMinor, 202000);
        expect(client.discountCalls.last, 'reset');
      });
    });

    test('back stays put when the reset fails, and can be tried again', () {
      final client = FakeOnepayClient(cardDiscounts: true);
      run(client, (c, settle) {
        apply(c, settle);
        c.back();
        client.resetDiscountError = _timeout;
        c.back();
        settle();
        expect(c.step, PaymentStep.discounts);
        expect(c.discountProblem, DiscountProblem.notRemoved);
        client.resetDiscountError = null;
        c.back();
        settle();
        expect(c.step, PaymentStep.methods);
      });
    });

    test('an unclear remove blocks paying until it is confirmed', () {
      final client = FakeOnepayClient(cardDiscounts: true);
      run(client, (c, settle) {
        apply(c, settle);
        fill(c, '4242 4242 4242 4242');
        expect(c.canPayCard, isTrue);
        client.resetDiscountError = _timeout;
        c.removeDiscount();
        settle();
        expect(c.discountProblem, DiscountProblem.notRemoved);
        expect(c.canPayCard, isFalse);
        // The first reset did reach the backend: nothing is left to remove.
        client.resetDiscountError = _refused;
        c.removeDiscount();
        settle();
        expect(c.hasDiscount, isFalse);
        expect(c.canPayCard, isTrue);
      });
    });

    test('a refused remove keeps the discount, which can still be paid', () {
      final client = FakeOnepayClient(cardDiscounts: true);
      run(client, (c, settle) {
        apply(c, settle);
        fill(c, '4242 4242 4242 4242');
        client.resetDiscountError = _refused;
        c.removeDiscount();
        settle();
        expect(c.hasDiscount, isTrue);
        expect(c.payableMinor, 171700);
        expect(c.canPayCard, isTrue);
      });
    });

    test('a refused apply leaves the full price and needs no reset', () {
      final client = FakeOnepayClient(
        cardDiscounts: true,
        applyDiscountError: _refused,
      );
      run(client, (c, settle) {
        apply(c, settle);
        expect(c.step, PaymentStep.discounts);
        expect(c.discountProblem, DiscountProblem.notApplied);
        c.payWithoutDiscount();
        expect(c.step, PaymentStep.card);
        expect(c.payableMinor, 202000);
        expect(client.discountCalls, ['list', 'apply sample']);
      });
    });

    test('an unclear apply is reset, and again before paying in full', () {
      final client = FakeOnepayClient(
        cardDiscounts: true,
        applyDiscountError: _timeout,
        resetDiscountError: _timeout,
      );
      run(client, (c, settle) {
        apply(c, settle);
        expect(c.discountProblem, DiscountProblem.notApplied);
        c.payWithoutDiscount();
        settle();
        expect(c.step, PaymentStep.discounts);
        expect(c.discountProblem, DiscountProblem.notRemoved);
        client.resetDiscountError = null;
        c.payWithoutDiscount();
        settle();
        expect(c.step, PaymentStep.card);
        expect(c.canPayCard, isFalse, reason: 'the form is still empty');
        expect(c.payableMinor, 202000);
      });
    });

    test('a list that does not load never blocks the normal payment', () {
      final client = FakeOnepayClient(
        cardDiscounts: true,
        discountsError: _timeout,
      );
      run(client, (c, settle) {
        expect(c.discountsState, DiscountsState.error);
        c.goToCard();
        fill(c, '4242 4242 4242 4242');
        expect(c.canPayCard, isTrue);
        c.back();
        c.openDiscounts(); // tries again by itself
        expect(c.discountsState, DiscountsState.loading);
        settle();
        expect(c.discountsState, DiscountsState.error);
        client.discountsError = null;
        c.retryDiscounts();
        settle();
        expect(c.discounts, hasLength(4));
      });
    });
  });

  testWidgets('journey: offer, wrong card, right card, receipt', (
    tester,
  ) async {
    HostedScreen.debugBuilder = (context, challenge, onReturn, onLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onLoaded());
      return TextButton(
        onPressed:
            () => onReturn(Uri.parse('onepay-fake://return?status=approved')),
        child: const Text('Bank confirm'),
      );
    };
    addTearDown(() => HostedScreen.debugBuilder = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final client = FakeOnepayClient(
      cardDiscounts: true,
      processingDelay: const Duration(milliseconds: 300),
    );
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );
    final result = OnepayIpg.pay(
      ctx,
      request: _request,
      config: OnepayConfig(
        client: client,
        nativeWallet: FakeNativeWallet(),
        successAutoCloseDelay: null,
      ),
    );
    await settle();
    expect(find.text('Debit or credit card'), findsOneWidget);
    expect(find.text('Up to 15% off'), findsOneWidget);

    await tester.tap(find.text('Card discounts available'));
    await settle();
    expect(find.text('Hill Country Bank'), findsOneWidget);
    expect(find.text('Pay 1,717.00'), findsOneWidget);

    await tester.tap(find.text('Sample Bank'));
    await settle();
    expect(find.text('15% off with Sample Bank'), findsOneWidget);
    expect(find.text('LKR 1,717.00'), findsOneWidget);
    expect(find.text('2,020.00'), findsOneWidget);
    expect(find.text('15% off'), findsOneWidget);
    expect(find.text('Pay LKR 1,717.00'), findsOneWidget);

    final number = find.byType(TextField).first;
    await tester.enterText(number, '5555555555554444');
    await settle();
    expect(find.text("This card isn't in the offer"), findsOneWidget);
    expect(find.text('Remove discount and pay LKR 2,020.00'), findsOneWidget);

    await tester.enterText(number, '4242424242424242');
    await settle();
    expect(find.text('Your card qualifies'), findsOneWidget);
    expect(find.text('You save LKR 303.00'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(1), '1240');
    await tester.enterText(find.byType(TextField).at(2), '123');
    await tester.enterText(find.byType(TextField).at(3), 'Nimal Perera');
    await tester.pump();
    await tester.tap(find.text('Pay LKR 1,717.00'));
    await settle();
    await tester.tap(find.text('Bank confirm'));
    await settle();
    expect(find.text('You saved LKR 303.00'), findsOneWidget);
    expect(find.text('LKR 2,020.00'), findsOneWidget);

    await tester.tap(find.text('Back to OneTicket.lk'));
    await settle();
    final receipt = (await result as PaymentSuccess).receipt;
    expect(receipt.amountMinor, 171700);
    expect(receipt.discountMinor, 30300);
    expect(receipt.amountBeforeDiscountMinor, 202000);
  });

  testWidgets('no overflow with problems, large text and long amounts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final client = FakeOnepayClient(
      cardDiscounts: true,
      applyDiscountError: _refused,
    );
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const Scaffold(body: SizedBox());
          },
        ),
      ),
    );
    unawaited(
      OnepayIpg.pay(
        ctx,
        request: const PaymentRequest(
          merchantName: 'OneTicket.lk',
          orderId: 'OT-88213456',
          amountMinor: 9999999900,
          customer: CustomerInfo(
            firstName: 'Nimal',
            lastName: 'Perera',
            phone: '+94771234567',
            email: 'nimal@example.com',
          ),
        ),
        config: OnepayConfig(client: client, successAutoCloseDelay: null),
      ),
    );
    await settle();
    await tester.tap(find.text('Card discounts available'));
    await settle();
    await tester.tap(find.text('Sample Bank'));
    await settle();
    expect(find.text('Discount not applied'), findsOneWidget);
    client
      ..applyDiscountError = null
      ..resetDiscountError = _timeout;
    await tester.ensureVisible(find.text('Sample Bank'));
    await tester.tap(find.text('Sample Bank'));
    await settle();
    await tester.enterText(find.byType(TextField).first, '5555555555554444');
    await settle();
    final remove = find.textContaining('Remove discount and pay');
    await tester.ensureVisible(remove);
    await settle();
    await tester.tap(remove);
    await settle();
    expect(find.text('Discount not removed'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
