import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/ui/widgets/components.dart';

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

/// Opens the card step on a 390 x 844 screen and returns the sheet height.
Future<double> _cardSheetHeight(
  WidgetTester tester, {
  required bool allowCardSaving,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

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
      request: _request,
      config: OnepayConfig(
        client: FakeOnepayClient(),
        nativeWallet: FakeNativeWallet(),
        allowCardSaving: allowCardSaving,
        successAutoCloseDelay: null,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
  await tester.tap(find.text('Debit or credit card'));
  await tester.pump();
  // Let the sheet's height animation finish.
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }

  // The sheet is the full-width AnimatedContainer with a fixed height.
  final sheet = find.byWidgetPredicate(
    (w) => w is AnimatedContainer && w.constraints?.maxWidth == double.infinity,
  );
  return tester.getSize(sheet).height;
}

void main() {
  setUpAll(loadTestFonts);

  testWidgets('card step is shorter when card saving is off', (tester) async {
    final withSaving = await _cardSheetHeight(tester, allowCardSaving: true);
    final toggle = tester.getSize(find.byType(SaveCardToggle)).height;

    // Replace the sheet with a fresh one without card saving.
    await tester.pumpWidget(const SizedBox());
    final withoutSaving = await _cardSheetHeight(
      tester,
      allowCardSaving: false,
    );

    expect(find.byType(SaveCardToggle), findsNothing);
    // The sheet loses exactly the toggle and the 14px gap above it.
    expect(withSaving - withoutSaving, toggle + 14);
    expect(withoutSaving, lessThan(withSaving));
  });
}
