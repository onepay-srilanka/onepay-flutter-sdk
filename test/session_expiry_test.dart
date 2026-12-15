import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/controller/payment_controller.dart';

import 'test_fonts.dart';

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

/// A two-minute session: it is treated as over after 1:45 (15 s safety
/// margin), and the warning starts at 0:45.
const _lifetime = Duration(minutes: 2);

PaymentController _make({
  Duration? lifetime = _lifetime,
  bool success = true,
  Duration? successAutoClose,
}) => PaymentController(
  request: _request,
  config: OnepayConfig(
    client: FakeOnepayClient(
      outcomeSuccess: success,
      sessionLifetime: lifetime,
    ),
    successAutoCloseDelay: successAutoClose,
    failureAutoCloseDelay: null,
  ),
);

void _fillCard(PaymentController c) {
  c
    ..goToCard()
    ..setCardNumber('4242 4242 4242 4242')
    ..setExpiry('12 / 40')
    ..setCvv('123')
    ..setHolderName('Nimal Perera');
}

void main() {
  setUpAll(loadTestFonts);

  test('warns during the last minute, then closes with session_expired', () {
    fakeAsync((async) {
      final c = _make()..init();
      PaymentResult? result;
      c.result.then((r) => result = r);
      async.flushMicrotasks();
      expect(c.loadState, LoadState.ready);
      expect(c.sessionEndingSoon, isFalse);

      async.elapse(const Duration(seconds: 44));
      expect(c.sessionEndingSoon, isFalse);

      async.elapse(const Duration(seconds: 2));
      expect(c.sessionEndingSoon, isTrue);
      expect(c.sessionSecondsLeft, 59);

      _fillCard(c); // still usable while warned
      expect(c.step, PaymentStep.card);

      async.elapse(const Duration(seconds: 60));
      async.flushMicrotasks();
      expect(result, isA<PaymentFailure>());
      final failure = result! as PaymentFailure;
      expect(failure.code, PaymentController.sessionExpiredCode);
      expect(failure.title, 'Payment session ended');
      // The card details are gone.
      expect(c.cardNumber, isEmpty);
      expect(async.periodicTimerCount, 0);
      c.dispose();
    });
  });

  test('a payment under way is never cut off; the sheet closes after it', () {
    fakeAsync((async) {
      final c = _make(success: false)..init();
      PaymentResult? result;
      c.result.then((r) => result = r);
      async.flushMicrotasks();

      async.elapse(const Duration(seconds: 100));
      _fillCard(c);
      c.submitCard();
      async.elapse(const Duration(milliseconds: 400));
      expect(c.step, PaymentStep.hosted);

      // The session runs out on the bank page.
      async.elapse(const Duration(seconds: 10));
      expect(c.sessionEnded, isTrue);
      expect(c.sessionEndingSoon, isFalse);
      expect(c.step, PaymentStep.hosted);
      expect(result, isNull);

      c.onHostedReturn(Uri.parse('onepay-fake://return?status=declined'));
      async.elapse(const Duration(seconds: 3));
      expect(c.step, PaymentStep.failed);
      expect(result, isNull, reason: 'the customer reads the decline first');

      // Another card would need a new session.
      c.retry();
      async.flushMicrotasks();
      expect(result, isA<PaymentFailure>());
      expect(
        (result! as PaymentFailure).code,
        PaymentController.sessionExpiredCode,
      );
      c.dispose();
    });
  });

  test('a payment that went through ends as a success', () {
    fakeAsync((async) {
      final c = _make(successAutoClose: const Duration(seconds: 4))..init();
      PaymentResult? result;
      c.result.then((r) => result = r);
      async.flushMicrotasks();

      async.elapse(const Duration(seconds: 103));
      _fillCard(c);
      c.submitCard();
      async.elapse(const Duration(milliseconds: 400));
      // The session runs out while the result is being confirmed.
      c.onHostedReturn(Uri.parse('onepay-fake://return?status=approved'));
      async.elapse(const Duration(seconds: 3));
      expect(c.step, PaymentStep.success);
      expect(c.sessionEnded, isTrue);
      expect(result, isNull);

      async.elapse(const Duration(seconds: 4));
      expect(result, isA<PaymentSuccess>());
      c.dispose();
    });
  });

  test('without a lifetime the session never ends on its own', () {
    fakeAsync((async) {
      final c = _make(lifetime: null)..init();
      PaymentResult? result;
      c.result.then((r) => result = r);
      async.flushMicrotasks();
      expect(async.periodicTimerCount, 0);

      async.elapse(const Duration(hours: 2));
      expect(result, isNull);
      expect(c.sessionEndingSoon, isFalse);
      c.dispose();
    });
  });

  test('closing stops the session clock', () {
    fakeAsync((async) {
      final c = _make()..init();
      async.flushMicrotasks();
      expect(async.periodicTimerCount, 1);
      c.close();
      expect(async.periodicTimerCount, 0);
      c.dispose();
    });
  });

  testWidgets('the sheet shows the warning and closes by itself', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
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
    PaymentResult? result;
    unawaited(
      OnepayIpg.pay(
        ctx,
        request: _request,
        config: OnepayConfig(
          client: FakeOnepayClient(sessionLifetime: _lifetime),
        ),
      ).then((r) => result = r),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.textContaining('payment session ends'), findsNothing);

    await tester.pump(const Duration(seconds: 50));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Your payment session ends in 0:54'), findsOneWidget);

    await tester.pump(const Duration(seconds: 55));
    await tester.pumpAndSettle();
    expect(result, isA<PaymentFailure>());
    expect(find.textContaining('payment session ends'), findsNothing);
  });
}
