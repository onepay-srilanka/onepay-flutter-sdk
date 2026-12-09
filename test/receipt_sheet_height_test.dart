import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/ui/widgets/components.dart';

import 'test_fonts.dart';
import 'package:onepay_ipg/src/features.dart';

/// Answers the payment at once with [outcome].
class _OutcomeClient extends FakeOnepayClient {
  _OutcomeClient(this.outcome);

  final PaymentOutcome outcome;

  @override
  Future<CardChargeResult> chargeGooglePay({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required GooglePaySetup setup,
    required String paymentDataJson,
    required String paidWith,
  }) async => ChargeFinished(outcome);
}

PaymentReceipt _receipt({bool discount = false, bool long = false}) =>
    PaymentReceipt(
      reference: long ? 'WQ3411861D0B4D28DAC5A4471' : 'OP-7K2M-91D',
      paidAt: DateTime(2026, 12, 2, 19, 36),
      paidWith: long ? 'Mastercard ending 4444 with Google Pay' : 'Google Pay',
      orderId: long ? 'OT-882134560000000000' : 'OT-88213456',
      amountMinor: discount ? 171700 : 202000,
      discountMinor: discount ? 30300 : 0,
      currency: 'LKR',
    );

final _sheet = find.byWidgetPredicate(
  (w) => w is AnimatedContainer && w.constraints?.maxWidth == double.infinity,
);

/// The final failure the bank's answer leads to.
Declined _declined({bool long = false}) => Declined(
  title: 'Your bank declined this card',
  message:
      long
          ? 'No money was taken. The card may have a limit or online payments '
              'turned off. Ask your bank to allow online payments, check the '
              'card limit and the expiry date, or use another card. You can '
              'start a new payment from the merchant.'
          : 'No money was taken.',
  code: 'declined',
);

/// Pays and returns the height of the sheet on the Paid screen, or on the final
/// failed screen when [failed].
Future<double> _resultSheet(
  WidgetTester tester, {
  bool failed = false,
  bool discount = false,
  bool save = false,
  bool autoClose = false,
  bool long = false,
  double textScale = 1,
  double safeBottom = 0,
  Size screen = const Size(390, 844),
}) async {
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = FakeViewPadding(bottom: safeBottom);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

  tester.platformDispatcher.clearTextScaleFactorTestValue();
  await tester.pumpWidget(const SizedBox());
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
      request: PaymentRequest(
        merchantName: long ? 'Colombo Harbour Ferry Tickets' : 'OneTicket.lk',
        orderId: 'OT-88213456',
        amountMinor: 202000,
        customer: const CustomerInfo(
          firstName: 'Nimal',
          lastName: 'Perera',
          phone: '+94771234567',
          email: 'nimal@example.com',
        ),
      ),
      config: OnepayConfig(
        client: _OutcomeClient(
          failed
              ? _declined(long: long)
              : Paid(_receipt(discount: discount, long: long)),
        ),
        nativeWallet: FakeNativeWallet(),
        successAutoCloseDelay: autoClose ? const Duration(minutes: 5) : null,
        failureAutoCloseDelay: autoClose ? const Duration(minutes: 5) : null,
        onSaveReceipt: save ? (_) async {} : null,
      ),
    ),
  );
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  await settle();
  await tester.tap(find.bySemanticsLabel('Buy with Google Pay'));
  await settle();
  expect(find.text(failed ? 'Payment failed' : 'Paid'), findsOneWidget);
  if (textScale != 1) {
    // Changed while the sheet is open: it has to fit again.
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    await settle();
  }
  expect(tester.takeException(), isNull);
  return tester.getSize(_sheet).height;
}

/// Closes the sheet, which also stops its auto-close timer.
Future<void> _close(WidgetTester tester) async {
  await tester.tap(find.byType(PayButton));
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(_sheet, findsNothing);
}

/// Space between the last block above the button and the button.
double _gap(WidgetTester tester, {required bool save}) {
  final above =
      save
          ? find.byType(OutlineButtonX)
          : find.bySemanticsLabel(RegExp('^(Paid LKR|Your bank declined)'));
  return tester.getRect(find.byType(PayButton)).top -
      tester.getRect(above).bottom;
}

void main() {
  // These tests cover Google Pay, which a release may still have turned off.
  setUpAll(() => OnepayFeatures.googlePay = true);
  tearDownAll(() => OnepayFeatures.googlePay = false);

  setUpAll(loadTestFonts);

  testWidgets('the Paid sheet fits its content in every combination', (
    tester,
  ) async {
    for (final discount in [false, true]) {
      for (final save in [false, true]) {
        for (final autoClose in [false, true]) {
          for (final (long, scale) in [
            (false, 1.0),
            (true, 1.0),
            (true, 1.2),
          ]) {
            final height = await _resultSheet(
              tester,
              discount: discount,
              save: save,
              autoClose: autoClose,
              long: long,
              textScale: scale,
              safeBottom: 34,
            );
            final why =
                'discount $discount, save $save, auto close $autoClose, '
                'long $long, text x$scale: $height';
            expect(_gap(tester, save: save), closeTo(120, 1.01), reason: why);
            final scroll = tester.state<ScrollableState>(
              find.byType(Scrollable).last,
            );
            expect(scroll.position.maxScrollExtent, 0, reason: why);
            expect(height, lessThan(844), reason: why);
            await _close(tester);
          }
        }
      }
    }
  });

  testWidgets('the final failed sheet fits its content the same way', (
    tester,
  ) async {
    for (final autoClose in [false, true]) {
      for (final (long, scale) in [(false, 1.0), (true, 1.0), (true, 1.2)]) {
        final height = await _resultSheet(
          tester,
          failed: true,
          autoClose: autoClose,
          long: long,
          textScale: scale,
          safeBottom: 34,
        );
        final why = 'auto close $autoClose, long $long, text x$scale: $height';
        expect(_gap(tester, save: false), closeTo(120, 1.01), reason: why);
        final scroll = tester.state<ScrollableState>(
          find.byType(Scrollable).last,
        );
        expect(scroll.position.maxScrollExtent, 0, reason: why);
        expect(height, lessThan(844), reason: why);
        await _close(tester);
      }
    }
  });

  testWidgets('a short screen with a long failure scrolls to the button', (
    tester,
  ) async {
    await _resultSheet(
      tester,
      failed: true,
      autoClose: true,
      long: true,
      textScale: 1.6,
      screen: const Size(320, 568),
    );
    await tester.ensureVisible(find.byType(PayButton));
    await tester.pump();
    expect(tester.getRect(find.byType(PayButton)).bottom, lessThan(568));
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('each extra row adds only its own height', (tester) async {
    final plain = await _resultSheet(tester);
    expect(plain, lessThan(550));
    expect(await _resultSheet(tester, save: true), plain + 14 + 48);
    final discounted = await _resultSheet(tester, discount: true);
    expect(discounted, greaterThan(plain + 20));
    expect(discounted, lessThan(plain + 45));
    expect(await _resultSheet(tester, safeBottom: 34), plain + 10);
  });

  testWidgets('a short screen gives up the free space before it scrolls', (
    tester,
  ) async {
    final full = await _resultSheet(tester, save: true);
    // 20 px too short for the whole sheet (8 px always stay free on top).
    final height = await _resultSheet(
      tester,
      save: true,
      screen: Size(390, full + 8 - 20),
    );
    expect(height, full - 20);
    expect(_gap(tester, save: true), closeTo(100, 1.01));
    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).last);
    expect(scroll.position.maxScrollExtent, 0);
  });

  testWidgets('a small screen with large text scrolls to the button', (
    tester,
  ) async {
    const screen = Size(320, 568);
    final height = await _resultSheet(
      tester,
      discount: true,
      save: true,
      autoClose: true,
      long: true,
      textScale: 1.6,
      screen: screen,
    );
    expect(height, screen.height - 8);
    await tester.ensureVisible(find.byType(PayButton));
    await tester.pump();
    expect(tester.getRect(find.byType(PayButton)).bottom, lessThan(568));
    expect(tester.takeException(), isNull);
    await _close(tester);
  });
}
