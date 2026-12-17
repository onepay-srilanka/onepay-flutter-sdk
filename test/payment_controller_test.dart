import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/controller/payment_controller.dart';
import 'package:onepay_ipg/src/features.dart';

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

PaymentController _make({
  bool success = true,
  NativeWallet? native,
  Duration? autoClose,
}) {
  return PaymentController(
    request: _request,
    config: OnepayConfig(
      client: FakeOnepayClient(outcomeSuccess: success),
      nativeWallet: native,
      successAutoCloseDelay: autoClose,
    ),
  );
}

void _fillCard(PaymentController c) {
  c
    ..goToCard()
    ..setCardNumber('4242 4242 4242 4242')
    ..setExpiry('12 / 40')
    ..setCvv('123')
    ..setHolderName('Nimal Perera');
}

void main() {
  // These tests cover Google Pay, which a release may still have turned off.
  setUpAll(() => OnepayFeatures.googlePay = true);
  tearDownAll(() => OnepayFeatures.googlePay = false);

  group('payment methods', () {
    PaymentController make(List<String> keys, {NativeWallet? native}) =>
        PaymentController(
          request: _request,
          config: OnepayConfig(
            client: FakeOnepayClient(providerKeys: keys),
            nativeWallet: native,
          ),
        );

    test('Google Pay needs a GPAY key, a native wallet and readiness', () {
      fakeAsync((async) {
        final without = make(['MASTERCARD'], native: FakeNativeWallet())
          ..init();
        final withKey = make([
          'MASTERCARD',
          'GPAY-LKR',
        ], native: FakeNativeWallet())..init();
        async.flushMicrotasks();
        expect(without.nativeWalletShown, isFalse);
        expect(withKey.nativeWalletShown, isTrue);
        without.dispose();
        withKey.dispose();
      });
    });

    test('hosted card (PAYCORP) goes processing -> hosted web view', () {
      fakeAsync((async) {
        final c = make(['PAYCORP'])..init();
        async.flushMicrotasks();
        c.goToCard(); // the own form is not available
        expect(c.step, PaymentStep.methods);

        c.openCard();
        expect(c.step, PaymentStep.processing);
        async.elapse(const Duration(seconds: 1));
        expect(c.step, PaymentStep.hosted);
        expect(c.challenge, isNotNull);

        c.cancelHosted();
        expect(c.step, PaymentStep.methods);
        c.dispose();
      });
    });

    group('PAYCORP with NTB-AMEX', () {
      const keys = ['PAYCROP', 'NTB-AMEX-LKR'];

      test('the Visa or Mastercard row opens the hosted page', () {
        fakeAsync((async) {
          final c = make(keys)..init();
          async.flushMicrotasks();
          c.openHostedCard();
          async.elapse(const Duration(seconds: 1));
          expect(c.step, PaymentStep.hosted);
          c.dispose();
        });
      });

      test('the Amex row pays on the own form', () {
        fakeAsync((async) {
          final c = make(keys)..init();
          async.flushMicrotasks();
          c.openCard();
          expect(c.step, PaymentStep.card);
          c
            ..setCardNumber('3782 822463 10005')
            ..setExpiry('12 / 40')
            ..setCvv('1234')
            ..setHolderName('Nimal Perera')
            ..submitCard();
          expect(c.step, PaymentStep.processing);
          c.dispose();
        });
      });

      test('a Visa on the Amex form is sent back to the options', () {
        fakeAsync((async) {
          final c = make(keys)..init();
          async.flushMicrotasks();
          _fillCard(c);
          c.submitCard();
          expect(c.step, PaymentStep.failed);
          expect(c.failureTitle, 'Use the Visa or Mastercard option');
          expect(c.recoverableFailure, isTrue);
          expect(c.retryStep, PaymentStep.methods);
          c.dispose();
        });
      });

      test('offers no discounts', () {
        fakeAsync((async) {
          final c = PaymentController(
            request: _request,
            config: OnepayConfig(
              client: FakeOnepayClient(providerKeys: keys, cardDiscounts: true),
            ),
          )..init();
          async.elapse(const Duration(seconds: 5));
          expect(c.methodsReady, isTrue);
          expect(c.discountsOffered, isFalse);
          c.dispose();
        });
      });

      test('other merchants have no second card row', () {
        fakeAsync((async) {
          final c = make(['PAYCORP'])..init();
          async.flushMicrotasks();
          c.openHostedCard();
          expect(c.step, PaymentStep.methods);
          c.dispose();
        });
      });
    });

    group('hosted card page request', () {
      PaymentController makeHosted(FakeOnepayClient client) =>
          PaymentController(
            request: _request,
            config: OnepayConfig(client: client),
          );

      test('shows "taking longer" after 8 s and can be cancelled', () {
        fakeAsync((async) {
          final c = makeHosted(
            FakeOnepayClient(
              providerKeys: ['PAYCORP'],
              hostedPageDelay: const Duration(seconds: 30),
            ),
          )..init();
          async.flushMicrotasks();
          c.openCard();
          expect(c.step, PaymentStep.processing);
          expect(c.processingTitle, 'Opening the secure card page');
          expect(c.canCancelProcessing, isTrue);
          expect(c.processingSlow, isFalse);

          async.elapse(PaymentController.slowRequestHint);
          expect(c.processingSlow, isTrue);

          c.cancelOpening();
          expect(c.step, PaymentStep.methods);
          expect(c.processingSlow, isFalse);
          // The late answer is ignored.
          async.elapse(const Duration(seconds: 30));
          expect(c.step, PaymentStep.methods);
          c.dispose();
        });
      });

      test('a timeout ends in a friendly failure that returns to methods', () {
        fakeAsync((async) {
          final c = makeHosted(
            FakeOnepayClient(
              providerKeys: ['PAYCORP'],
              hostedPageError: const OnepayApiException(
                OnepayApiErrorKind.timeout,
                'timed out',
              ),
            ),
          )..init();
          async.flushMicrotasks();
          c.openCard();
          async.elapse(const Duration(seconds: 1));
          expect(c.step, PaymentStep.failed);
          expect(c.failureTitle, 'Request timed out');
          expect(c.canCancelProcessing, isFalse);

          c.retry();
          expect(c.step, PaymentStep.methods);
          c.dispose();
        });
      });

      test('a network error says so', () {
        fakeAsync((async) {
          final c = makeHosted(
            FakeOnepayClient(
              providerKeys: ['PAYCORP'],
              hostedPageError: const OnepayApiException(
                OnepayApiErrorKind.network,
                'offline',
              ),
            ),
          )..init();
          async.flushMicrotasks();
          c.openCard();
          async.elapse(const Duration(seconds: 1));
          expect(c.failureTitle, 'No connection');
          c.dispose();
        });
      });

      test('a page that fails to load in the web view fails the step', () {
        fakeAsync((async) {
          final c = makeHosted(FakeOnepayClient(providerKeys: ['PAYCORP']))
            ..init();
          async.flushMicrotasks();
          c.openCard();
          async.elapse(const Duration(seconds: 1));
          expect(c.step, PaymentStep.hosted);

          c.hostedPageFailed();
          expect(c.step, PaymentStep.failed);
          c.retry();
          expect(c.step, PaymentStep.methods);
          c.dispose();
        });
      });
    });

    test('a card the merchant has no gateway for is refused up front', () {
      fakeAsync((async) {
        final c = make(['MASTERCARD'])..init();
        async.flushMicrotasks();
        c
          ..goToCard()
          ..setCardNumber('3782 822463 10005')
          ..setExpiry('12 / 40')
          ..setCvv('1234')
          ..setHolderName('Nimal Perera');
        c.submitCard();
        expect(c.step, PaymentStep.failed);
        expect(c.failureTitle, 'Card not accepted');
        c.retry();
        expect(c.step, PaymentStep.card);
        c.dispose();
      });
    });

    test('own card (MASTERCARD) opens the card form', () {
      fakeAsync((async) {
        final c = make(['MASTERCARD'])..init();
        async.flushMicrotasks();
        c.openCard();
        expect(c.step, PaymentStep.card);
        c.dispose();
      });
    });

    test('a wallet the backend did not enable cannot be picked', () {
      fakeAsync((async) {
        final c = make(['MASTERCARD', 'FRIMI'])..init();
        async.flushMicrotasks();
        c.pickWallet(WalletProvider.qplus);
        expect(c.step, PaymentStep.methods);
        c.pickWallet(WalletProvider.frimi);
        expect(c.step, PaymentStep.wallet);
        c.dispose();
      });
    });
  });

  group('checkout loading', () {
    test(
      'create + verify move loading -> ready and expose the transaction',
      () {
        fakeAsync((async) {
          final c = PaymentController(
            request: _request,
            config: OnepayConfig(
              client: FakeOnepayClient(loadDelay: const Duration(seconds: 1)),
            ),
          )..init();
          expect(c.loadState, LoadState.loading);
          c.goToCard(); // ignored while loading
          expect(c.step, PaymentStep.methods);
          async.elapse(const Duration(seconds: 1));
          expect(c.loadState, LoadState.ready);
          expect(c.transaction?.ipgTransactionId, 'FAKE-IPG-TXN');
          expect(c.paymentOptions, isNotNull);
          c.goToCard();
          expect(c.step, PaymentStep.card);
          c.dispose();
        });
      },
    );

    test('failure shows an error and retryLoad recovers', () {
      fakeAsync((async) {
        final client = FakeOnepayClient(failLoad: true);
        final c = PaymentController(
          request: _request,
          config: OnepayConfig(client: client),
        )..init();
        async.flushMicrotasks();
        expect(c.loadState, LoadState.error);
        expect(c.loadError?.kind, OnepayApiErrorKind.network);
        c.pickWallet(WalletProvider.frimi); // ignored
        expect(c.step, PaymentStep.methods);

        client.failLoad = false;
        c.retryLoad();
        async.flushMicrotasks();
        expect(c.loadState, LoadState.ready);
        expect(c.loadError, isNull);
        c.dispose();
      });
    });

    test('closing during load ignores the late result', () {
      fakeAsync((async) {
        final c = PaymentController(
          request: _request,
          config: OnepayConfig(
            client: FakeOnepayClient(loadDelay: const Duration(seconds: 1)),
          ),
        )..init();
        c.close();
        async.elapse(const Duration(seconds: 2));
        expect(c.loadState, LoadState.loading);
        expect(c.transaction, isNull);
        c.dispose();
      });
    });
  });

  test('starts on methods and can be cancelled', () async {
    final c = _make();
    expect(c.step, PaymentStep.methods);
    c.close();
    expect(await c.result, isA<PaymentCancelled>());
    c.dispose();
  });

  test('pay button stays disabled until the card is valid', () {
    final c = _make()..goToCard();
    expect(c.cardComplete, isFalse);
    c
      ..setCardNumber('4242 4242 4242 4241') // fails Luhn
      ..setExpiry('12 / 40')
      ..setCvv('123');
    expect(c.cardComplete, isFalse);
    c.setCardNumber('4242 4242 4242 4242');
    expect(c.cardComplete, isFalse, reason: 'the name on the card is required');
    c.setHolderName('   ');
    expect(c.cardComplete, isFalse);
    c.setHolderName('Nimal Perera');
    expect(c.cardComplete, isTrue);
    expect(c.brand, CardBrand.visa);
    c.dispose();
  });

  test('card journey: processing -> hosted -> processing -> success', () {
    fakeAsync((async) {
      final c = _make()..init();
      async.flushMicrotasks();
      _fillCard(c);
      c.submitCard();
      expect(c.step, PaymentStep.processing);
      async.elapse(const Duration(milliseconds: 400));
      expect(c.step, PaymentStep.hosted);
      expect(c.challenge, isNotNull);

      c.onHostedReturn(Uri.parse('onepay-fake://return?status=approved'));
      expect(c.step, PaymentStep.processing);
      async.elapse(const Duration(seconds: 3));
      expect(c.step, PaymentStep.success);
      expect(c.receipt!.paidWith, 'VISA ending 4242');

      c.close();
      c.dispose();
    });
  });

  test('an accepted charge keeps processing until the result arrives', () {
    fakeAsync((async) {
      final c = PaymentController(
        request: _request,
        config: OnepayConfig(
          client: FakeOnepayClient(chargePending: true),
          successAutoCloseDelay: null,
        ),
      )..init();
      async.flushMicrotasks();
      _fillCard(c);
      c.submitCard();
      async.elapse(const Duration(milliseconds: 400));
      expect(c.step, PaymentStep.processing);
      expect(c.challenge, isNull);

      async.elapse(const Duration(seconds: 3));
      expect(c.step, PaymentStep.success);
      c.close();
      c.dispose();
    });
  });

  test(
    'a merchant without a card gateway sends the customer back to methods',
    () {
      fakeAsync((async) {
        final c = PaymentController(
          request: _request,
          config: OnepayConfig(
            client: _UnavailableClient(),
            failureAutoCloseDelay: const Duration(seconds: 3),
          ),
        )..init();
        async.flushMicrotasks();
        _fillCard(c);
        c.submitCard();
        async.elapse(const Duration(milliseconds: 400));
        expect(c.step, PaymentStep.failed);
        expect(c.merchantUnavailable, isTrue);
        expect(c.failureAutoCloses, isFalse);

        async.elapse(const Duration(seconds: 10));
        expect(c.step, PaymentStep.failed, reason: 'must not close by itself');
        c.retry();
        expect(c.step, PaymentStep.methods);
        c.dispose();
      });
    },
  );

  test('a bank rejection from the card service shows the decline', () {
    fakeAsync((async) {
      final c = PaymentController(
        request: _request,
        config: OnepayConfig(client: _RejectingClient()),
      )..init();
      async.flushMicrotasks();
      _fillCard(c);
      c.submitCard();
      async.elapse(const Duration(milliseconds: 400));
      expect(c.step, PaymentStep.failed);
      expect(c.failureTitle, 'Card declined');
      c.retry();
      expect(c.step, PaymentStep.card);
      c.dispose();
    });
  });

  test('declined card goes to failed and retry returns to the card step', () {
    fakeAsync((async) {
      final c = _make(success: false)..init();
      async.flushMicrotasks();
      _fillCard(c);
      c.submitCard();
      async.elapse(const Duration(milliseconds: 400));
      c.onHostedReturn(Uri.parse('onepay-fake://return?status=approved'));
      async.elapse(const Duration(seconds: 3));
      expect(c.step, PaymentStep.failed);
      expect(c.retryStep, PaymentStep.card);
      c.retry();
      expect(c.step, PaymentStep.card);
      expect(c.cardNumber, isEmpty, reason: 'PAN is wiped after a failure');
      c.dispose();
    });
  });

  test('hosted cancel returns to the card form', () {
    fakeAsync((async) {
      final c = _make()..init();
      async.flushMicrotasks();
      _fillCard(c);
      c.submitCard();
      async.elapse(const Duration(milliseconds: 400));
      c.cancelHosted();
      expect(c.step, PaymentStep.card);
      c.dispose();
    });
  });

  group('wallet', () {
    PaymentController wallet(
      FakeAsync async,
      FakeOnepayClient client, {
      WalletProvider provider = WalletProvider.frimi,
    }) {
      final c = PaymentController(
        request: _request,
        config: OnepayConfig(client: client, successAutoCloseDelay: null),
      )..init();
      async.flushMicrotasks();
      return c
        ..pickWallet(provider)
        ..setPhone('77 123 4567');
    }

    test('the request is sent from the phone screen, then 2 minutes run', () {
      fakeAsync((async) {
        final c = wallet(async, FakeOnepayClient());
        expect(c.phoneComplete, isTrue);
        c.sendWalletRequest();
        expect(c.step, PaymentStep.wallet);
        expect(c.walletSending, isTrue);
        expect(c.canGoBack, isFalse);
        c.back();
        async.elapse(const Duration(milliseconds: 300));
        expect(c.step, PaymentStep.walletWait);
        expect(c.countdownSeconds, 120);
        async.elapse(const Duration(seconds: 2));
        expect(c.countdownSeconds, 118);
        async.elapse(const Duration(seconds: 4));
        expect(c.step, PaymentStep.success);
        expect(c.receipt!.paidWith, 'FriMi wallet');
        c.dispose();
      });
    });

    test('a rejected request stays on the phone screen until edited', () {
      fakeAsync((async) {
        final client =
            FakeOnepayClient()
              ..walletRequestResult = const WalletRequestRejected(
                title: 'Check your mobile number',
                message: 'm',
              );
        final c = wallet(async, client);
        c.sendWalletRequest();
        async.elapse(const Duration(seconds: 1));
        expect(c.step, PaymentStep.wallet);
        expect(c.walletSending, isFalse);
        expect(c.walletProblem!.title, 'Check your mobile number');
        c.setPhone('77 123 4568');
        expect(c.walletProblem, isNull);

        client.walletRequestResult = const WalletRequestSent();
        c.sendWalletRequest();
        async.elapse(const Duration(seconds: 1));
        expect(c.step, PaymentStep.walletWait);
        c.dispose();
      });
    });

    test('request errors are explained on the phone screen', () {
      for (final (kind, title) in [
        (OnepayApiErrorKind.network, 'No connection'),
        (OnepayApiErrorKind.server, 'Qplus is unavailable right now'),
        (OnepayApiErrorKind.configuration, "Qplus can't be used here"),
      ]) {
        fakeAsync((async) {
          final c = wallet(
            async,
            FakeOnepayClient()
              ..walletRequestError = OnepayApiException(kind, 'x'),
            provider: WalletProvider.qplus,
          );
          c.sendWalletRequest();
          async.elapse(const Duration(seconds: 1));
          expect(c.step, PaymentStep.wallet);
          expect(c.walletProblem!.title, title);
          c.dispose();
        });
      }
    });

    test('a declined request fails with wallet wording', () {
      fakeAsync((async) {
        final c = wallet(async, FakeOnepayClient(outcomeSuccess: false));
        c.sendWalletRequest();
        async.elapse(const Duration(seconds: 6));
        expect(c.step, PaymentStep.failed);
        expect(c.failureTitle, 'FriMi payment not completed');
        expect(c.failureMessage, isNot(contains('card')));
        expect(c.failureMessage, isNot(contains('bank')));
        c.dispose();
      });
    });

    test('no answer in time is unconfirmed, never "not charged"', () {
      fakeAsync((async) {
        final c = wallet(
          async,
          FakeOnepayClient(walletApprovalDelay: const Duration(minutes: 10)),
          provider: WalletProvider.qplus,
        );
        c.sendWalletRequest();
        async.elapse(const Duration(seconds: 119));
        expect(c.step, PaymentStep.walletWait);
        async.elapse(const Duration(seconds: 2));
        expect(c.step, PaymentStep.failed);
        expect(c.failureTitle, 'No answer from Qplus yet');
        expect(c.canRetry, isFalse);
        expect(c.failureAutoCloses, isFalse);
        c.dispose();
      });
    });

    test('a client that never answers does not hold the sheet forever', () {
      fakeAsync((async) {
        final c = wallet(async, _SilentWalletClient());
        c.sendWalletRequest();
        async.elapse(const Duration(seconds: 121));
        expect(c.step, PaymentStep.walletWait);
        expect(c.countdownSeconds, 0);
        async.elapse(PaymentController.walletResultGrace);
        expect(c.step, PaymentStep.failed);
        expect(c.canRetry, isFalse);
        c.dispose();
      });
    });
  });

  test('Google Pay: token goes straight to processing then success', () {
    fakeAsync((async) {
      final c = _make(native: FakeNativeWallet());
      c.init();
      async.flushMicrotasks();
      expect(c.nativeWalletAvailable, isTrue);
      c.payWithNativeWallet();
      async.elapse(const Duration(milliseconds: 700));
      expect(c.step, PaymentStep.processing);
      async.elapse(const Duration(seconds: 3));
      expect(c.step, PaymentStep.success);
      expect(c.receipt!.paidWith, 'Google Pay');
      c.dispose();
    });
  });

  test('success closes itself after the configured delay', () {
    fakeAsync((async) {
      final c = _make(
        native: FakeNativeWallet(),
        autoClose: const Duration(seconds: 4),
      );
      c.init();
      async.flushMicrotasks();
      c.payWithNativeWallet();
      async.elapse(const Duration(seconds: 3));
      expect(c.step, PaymentStep.success);
      PaymentResult? result;
      c.result.then((r) => result = r);
      async.elapse(const Duration(seconds: 5));
      expect(result, isA<PaymentSuccess>());
      c.dispose();
    });
  });

  test('closing on the failure screen reports a PaymentFailure', () {
    fakeAsync((async) {
      final c = _make(success: false, native: FakeNativeWallet());
      c.init();
      async.flushMicrotasks();
      c.payWithNativeWallet();
      async.elapse(const Duration(seconds: 4));
      expect(c.step, PaymentStep.failed);
      PaymentResult? result;
      c.result.then((r) => result = r);
      c.close();
      async.flushMicrotasks();
      expect(result, isA<PaymentFailure>());
      c.dispose();
    });
  });

  group('result watching', () {
    PaymentController hostedController(FakeOnepayClient client) =>
        PaymentController(
          request: _request,
          config: OnepayConfig(client: client, successAutoCloseDelay: null),
        );

    PaymentReceipt receipt() => PaymentReceipt(
      reference: 'SN5H1',
      paidAt: DateTime(2026, 1, 1),
      paidWith: 'Card',
      orderId: _request.orderId,
      amountMinor: _request.amountMinor,
      currency: 'LKR',
    );

    test('a paid result ends the hosted page without its redirect', () {
      fakeAsync((async) {
        final client = FakeOnepayClient();
        client.statusChecks.addAll([null, null, Paid(receipt())]);
        final c = hostedController(client)..init();
        async.flushMicrotasks();
        _fillCard(c);
        c.submitCard();
        async.elapse(const Duration(milliseconds: 400));
        expect(c.step, PaymentStep.hosted);

        async.elapse(PaymentController.hostedWatchInterval * 2);
        expect(c.step, PaymentStep.hosted, reason: 'still pending');
        async.elapse(PaymentController.hostedWatchInterval);
        expect(c.step, PaymentStep.success);
        expect(c.challenge, isNull);
        c.close();
        c.dispose();
      });
    });

    test('a failed result ends the hosted page with a retry', () {
      fakeAsync((async) {
        final client = FakeOnepayClient();
        client.statusChecks.add(
          const Declined(
            title: 'Payment was not completed',
            message: 'm',
            code: 'failed',
          ),
        );
        final c = hostedController(client)..init();
        async.flushMicrotasks();
        _fillCard(c);
        c.submitCard();
        async.elapse(const Duration(milliseconds: 400));
        async.elapse(PaymentController.hostedWatchInterval);
        expect(c.step, PaymentStep.failed);
        expect(c.canRetry, isTrue);
        expect(c.retryStep, PaymentStep.card);
        c.close();
        c.dispose();
      });
    });

    test('a check that errors is not a failed payment', () {
      fakeAsync((async) {
        final client = FakeOnepayClient();
        final c = hostedController(client)..init();
        async.flushMicrotasks();
        _fillCard(c);
        c.submitCard();
        async.elapse(const Duration(milliseconds: 400));
        async.elapse(PaymentController.hostedWatchInterval * 5);
        expect(c.step, PaymentStep.hosted);
        c.cancelHosted();
        c.dispose();
      });
    });

    test('the watch stops when the customer cancels', () {
      fakeAsync((async) {
        final client = FakeOnepayClient();
        client.statusChecks.add(Paid(receipt()));
        final c = hostedController(client)..init();
        async.flushMicrotasks();
        _fillCard(c);
        c.submitCard();
        async.elapse(const Duration(milliseconds: 400));
        c.cancelHosted();
        async.elapse(PaymentController.hostedWatchInterval * 3);
        expect(c.step, PaymentStep.card);
        c.dispose();
      });
    });

    test('an unconfirmed payment cannot be retried', () {
      fakeAsync((async) {
        final client = FakeOnepayClient();
        client.statusChecks.add(const Unconfirmed());
        final c = hostedController(client)..init();
        async.flushMicrotasks();
        _fillCard(c);
        c.submitCard();
        async.elapse(const Duration(milliseconds: 400));
        async.elapse(PaymentController.hostedWatchInterval);
        expect(c.step, PaymentStep.failed);
        expect(c.canRetry, isFalse);
        expect(c.failureTitle, contains('still confirming'));
        c.close();
        c.dispose();
      });
    });
  });
}

class _RejectingClient extends FakeOnepayClient {
  @override
  Future<CardChargeResult> chargeCard({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required int providerId,
    required CardDetails card,
    required bool saveCard,
  }) async => const ChargeFinished(
    Declined(title: 'Card declined', message: 'Not accepted.'),
  );
}

class _UnavailableClient extends FakeOnepayClient {
  @override
  Future<CardChargeResult> chargeCard({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required int providerId,
    required CardDetails card,
    required bool saveCard,
  }) async => const ChargeFinished(
    Declined(
      title: 'Card payments unavailable',
      message: 'This merchant cannot take card payments right now.',
      code: Declined.merchantUnavailableCode,
    ),
  );
}

class _SilentWalletClient extends FakeOnepayClient {
  @override
  Future<PaymentOutcome> awaitWalletApproval({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required WalletProvider wallet,
    required String paidWith,
    required Duration timeout,
  }) => Completer<PaymentOutcome>().future;
}
