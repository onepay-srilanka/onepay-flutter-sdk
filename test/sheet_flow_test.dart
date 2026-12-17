import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/ui/screens/hosted_screen.dart';
import 'package:onepay_ipg/src/ui/widgets/motion_widgets.dart';

import 'test_fonts.dart';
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

Future<void> _open(
  WidgetTester tester, {
  required FakeOnepayClient client,
  required void Function(Future<PaymentResult>) onFuture,
  bool native = true,
  ThemeMode mode = ThemeMode.light,
}) async {
  await tester.binding.setSurfaceSize(const Size(390, 844));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  late BuildContext ctx;
  await tester.pumpWidget(
    MaterialApp(
      themeMode: mode,
      darkTheme: ThemeData.dark(),
      home: Builder(
        builder: (c) {
          ctx = c;
          return const Scaffold(body: SizedBox());
        },
      ),
    ),
  );
  onFuture(
    OnepayIpg.pay(
      ctx,
      request: _request,
      config: OnepayConfig(
        client: client,
        nativeWallet: native ? FakeNativeWallet() : null,
        successAutoCloseDelay: null,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 700));
  await tester.pump(const Duration(milliseconds: 700));
}

/// Stands in for the web view and counts how often it is created.
class _FakePage extends StatefulWidget {
  const _FakePage({required this.onCreated, required this.onLoaded});

  final VoidCallback onCreated;
  final VoidCallback onLoaded;

  @override
  State<_FakePage> createState() => _FakePageState();
}

class _FakePageState extends State<_FakePage> {
  @override
  void initState() {
    super.initState();
    widget.onCreated();
    WidgetsBinding.instance.addPostFrameCallback((_) => widget.onLoaded());
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

/// Asks for 3-D Secure on a page with a long host name.
class _LongHostClient extends FakeOnepayClient {
  _LongHostClient(this.host);

  final String host;

  @override
  Future<CardChargeResult> chargeCard({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required int providerId,
    required CardDetails card,
    required bool saveCard,
  }) async => ChallengeRequired(
    HostedChallenge(
      sessionId: 's',
      returnUrl: Uri.parse('onepay-fake://return'),
      html: '<html></html>',
      displayHost: host,
    ),
  );
}

void main() {
  // These tests cover Google Pay, which a release may still have turned off.
  setUpAll(() => OnepayFeatures.googlePay = true);
  tearDownAll(() => OnepayFeatures.googlePay = false);

  setUpAll(loadTestFonts);
  setUp(() {
    HostedScreen.debugBuilder = (context, challenge, onReturn, onLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) => onLoaded());
      return Center(
        child: TextButton(
          onPressed:
              () => onReturn(Uri.parse('onepay-fake://return?status=approved')),
          child: const Text('Bank confirm'),
        ),
      );
    };
  });
  tearDown(() => HostedScreen.debugBuilder = null);

  testWidgets('methods screen shows chip, Google Pay, card and wallets', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    await _open(tester, client: FakeOnepayClient(), onFuture: (v) => f = v);

    expect(find.text('Paying OneTicket.lk'), findsOneWidget);
    expect(find.text('LKR 2,020.00'), findsOneWidget);
    expect(find.text('Order OT-88213456'), findsOneWidget);
    expect(find.text('Buy with'), findsOneWidget);
    expect(find.text('Debit or credit card'), findsOneWidget);
    expect(find.text('FriMi'), findsOneWidget);
    expect(find.text('Secured by '), findsNothing); // rich text, not plain
    expect(find.bySemanticsLabel('Close payment sheet'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(await f, isA<PaymentCancelled>());
  });

  testWidgets('hides Google Pay and the divider without a native wallet', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: FakeOnepayClient(),
      native: false,
      onFuture: (v) => f = v,
    );
    expect(find.text('Buy with'), findsNothing);
    expect(find.text('or pay with'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await f;
  });

  testWidgets('card flow: form -> bank page -> processing -> paid', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: FakeOnepayClient(
        processingDelay: const Duration(milliseconds: 500),
        networkDelay: const Duration(milliseconds: 100),
      ),
      onFuture: (v) => f = v,
    );

    await tester.tap(find.text('Debit or credit card'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Card details'), findsOneWidget);

    // Pay is disabled until the form is valid.
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '4242424242424242');
    await tester.enterText(fields.at(1), '1240');
    await tester.enterText(fields.at(2), '123');
    await tester.enterText(fields.at(3), 'Nimal Perera');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400)); // badge fade-in
    expect(find.bySemanticsLabel('VISA'), findsOneWidget);
    expect(find.text('Pay LKR 2,020.00'), findsOneWidget);

    await tester.tap(find.text('Pay LKR 2,020.00'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('Confirming with your bank'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Bank confirm'), findsOneWidget);

    await tester.tap(find.text('Bank confirm'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('VISA ending 4242'), findsOneWidget);

    await tester.tap(find.text('Back to OneTicket.lk'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final result = await f as PaymentSuccess;
    expect(result.reference, 'OP-7K2M-91D');
  });

  testWidgets('a long bank host does not cut off the page header', (
    tester,
  ) async {
    const host = 'authentication.cardinalcommerce.bank.example.lk';
    await _open(tester, client: _LongHostClient(host), onFuture: (_) {});
    await tester.tap(find.text('Debit or credit card'));
    await tester.pump(const Duration(milliseconds: 700));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '4242424242424242');
    await tester.enterText(fields.at(1), '1240');
    await tester.enterText(fields.at(2), '123');
    await tester.enterText(fields.at(3), 'Nimal Perera');
    await tester.pump();
    await tester.tap(find.text('Pay LKR 2,020.00'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));

    final label = find.text("You're on a secure payment page");
    for (final finder in [label, find.text(host)]) {
      final paragraph = tester.renderObject<RenderParagraph>(finder);
      expect(paragraph.maxLines, isNull);
      expect(paragraph.overflow, isNot(TextOverflow.ellipsis));
    }
    expect(
      tester.getTopLeft(find.text(host)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(label).dy),
    );

    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 700));
  });

  // A RenderFlex overflow fails the test by itself.
  for (final (name, size, keyboard) in [
    ('a small phone', const Size(320, 568), 336.0),
    ('landscape', const Size(844, 390), 220.0),
  ]) {
    testWidgets('the keyboard on $name overflows nothing', (tester) async {
      var pages = 0;
      HostedScreen.debugBuilder =
          (context, challenge, onReturn, onLoaded) =>
              _FakePage(onCreated: () => pages++, onLoaded: onLoaded);
      await _open(
        tester,
        client: FakeOnepayClient(
          processingDelay: const Duration(milliseconds: 500),
          networkDelay: const Duration(milliseconds: 100),
        ),
        onFuture: (_) {},
      );
      Future<void> settle() async {
        for (var i = 0; i < 3; i++) {
          await tester.pump(const Duration(milliseconds: 300));
        }
      }

      void setKeyboard(double height) {
        tester.view.viewInsets = FakeViewPadding(
          bottom: height * tester.view.devicePixelRatio,
        );
      }

      addTearDown(tester.view.resetViewInsets);

      await tester.tap(find.text('Debit or credit card'));
      await settle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(0), '4242424242424242');
      await tester.enterText(fields.at(1), '1240');
      await tester.enterText(fields.at(2), '123');
      await tester.enterText(fields.at(3), 'Nimal Perera');
      await tester.pump();
      await tester.ensureVisible(find.text('Pay LKR 2,020.00'));
      await tester.pump();
      await tester.tap(find.text('Pay LKR 2,020.00'));
      await tester.pump();

      // Processing, with the form's keyboard still up.
      await tester.binding.setSurfaceSize(size);
      setKeyboard(keyboard);
      await tester.pump(const Duration(milliseconds: 20));
      setKeyboard(0);
      await settle();

      // The bank page, where the keyboard comes and goes for the code.
      expect(pages, 1);
      setKeyboard(keyboard);
      await settle();
      expect(find.text("You're on a secure payment page"), findsNothing);
      setKeyboard(0);
      await settle();
      expect(pages, 1, reason: 'the page must not reload');

      // Leaving the page stops its result checks.
      await tester.binding.setSurfaceSize(const Size(390, 844));
      await settle();
      await tester.tap(find.text('Cancel'));
      await settle();
    });
  }

  testWidgets('declined payment shows the failure card with the details', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: FakeOnepayClient(
        outcomeSuccess: false,
        processingDelay: const Duration(milliseconds: 300),
      ),
      onFuture: (v) => f = v,
    );
    await tester.tap(find.bySemanticsLabel('Buy with Google Pay'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Your bank declined this card'), findsOneWidget);
    expect(
      find.textContaining('Not charged', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Tried with'), findsOneWidget);
    expect(find.text('Paying OneTicket.lk'), findsNothing);
    await tester.pump(const Duration(milliseconds: 700));
    // Taller than the 1002 card. The test MediaQuery is 600 high, which caps it.
    expect(
      tester.getSize(find.byType(AnimatedContainer).first).height,
      greaterThan(536),
    );
    expect(find.text('Order'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect((await f as PaymentFailure).code, 'declined');
  });

  testWidgets('a merchant without a card gateway offers other options', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    await _open(tester, client: _NoCardGatewayClient(), onFuture: (v) => f = v);
    await tester.tap(find.text('Debit or credit card'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '4242424242424242');
    await tester.enterText(fields.at(1), '1240');
    await tester.enterText(fields.at(2), '123');
    await tester.enterText(fields.at(3), 'Nimal Perera');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Pay LKR 2,020.00'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));

    expect(find.text('Card payments unavailable'), findsOneWidget);
    expect(find.text('Try another payment option'), findsOneWidget);
    expect(find.textContaining('Back to'), findsNothing);
    // The older, shorter card under the amount chip, not the receipt layout.
    expect(find.text('Paying OneTicket.lk'), findsOneWidget);
    expect(find.text('Payment failed'), findsNothing);
    expect(tester.getSize(find.byType(AnimatedContainer).first).height, 536);

    await tester.tap(find.text('Try another payment option'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Debit or credit card'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(await f, isA<PaymentCancelled>());
  });

  Future<void> payWithCard(WidgetTester tester) async {
    await tester.tap(find.text('Debit or credit card'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '4242424242424242');
    await tester.enterText(fields.at(1), '1240');
    await tester.enterText(fields.at(2), '123');
    await tester.enterText(fields.at(3), 'Nimal Perera');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Pay LKR 2,020.00'));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));
  }

  testWidgets('a card service that cannot be reached offers Try again', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: _FailingCardClient(OnepayApiErrorKind.timeout),
      onFuture: (v) => f = v,
    );
    await payWithCard(tester);

    expect(find.text('Request timed out'), findsOneWidget);
    expect(find.text('Paying OneTicket.lk'), findsOneWidget);
    expect(find.text('Payment failed'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Choose a different method'), findsOneWidget);
    expect(find.textContaining('Back to'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Card details'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(await f, isA<PaymentCancelled>());
  });

  testWidgets('a setup error only offers the other payment options', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: _FailingCardClient(OnepayApiErrorKind.configuration),
      onFuture: (v) => f = v,
    );
    await payWithCard(tester);

    expect(find.text('Card payments unavailable'), findsOneWidget);
    expect(find.text('Try another payment option'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(find.text('Choose a different method'), findsNothing);

    await tester.tap(find.text('Try another payment option'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Debit or credit card'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await f;
  });

  testWidgets('wallet: errors show on the phone screen, then it waits', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    final client = FakeOnepayClient(
        walletApprovalDelay: const Duration(minutes: 10),
      )
      ..walletRequestResult = const WalletRequestRejected(
        title: 'FriMi is unavailable right now',
        message:
            'Please try again in a moment, or go back and choose another way '
            'to pay.',
      );
    await _open(tester, client: client, onFuture: (v) => f = v);
    await tester.tap(find.text('FriMi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.textContaining('2 minutes to approve'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '+94772121315');
    await tester.pump();
    expect(find.text('77 212 1315'), findsOneWidget);

    await tester.tap(find.text('Send payment request'));
    await tester.pump();
    expect(find.text('Sending request…'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('FriMi is unavailable right now'), findsOneWidget);
    expect(tester.takeException(), isNull);

    client.walletRequestResult = const WalletRequestSent();
    await tester.tap(find.text('Send payment request'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Request sent to +94 77 212 1315'), findsOneWidget);

    await tester.pump(const Duration(seconds: 121));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('No answer from FriMi yet'), findsOneWidget);
    expect(
      find.textContaining('Not charged', findRichText: true),
      findsNothing,
    );
    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect((await f as PaymentFailure).code, 'unconfirmed');
  });

  testWidgets('dark mode renders the dark tokens', (tester) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: FakeOnepayClient(),
      mode: ThemeMode.dark,
      onFuture: (v) => f = v,
    );
    expect(find.text('Debit or credit card'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await f;
  });

  testWidgets('shows a skeleton while loading, then the methods', (
    tester,
  ) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: FakeOnepayClient(loadDelay: const Duration(seconds: 3)),
      onFuture: (v) => f = v,
    );
    // Chrome is already there; methods are not.
    expect(find.text('Paying OneTicket.lk'), findsOneWidget);
    expect(find.byType(ShimmerBox), findsWidgets);
    expect(find.text('Debit or credit card'), findsNothing);

    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ShimmerBox), findsNothing);
    expect(find.text('Debit or credit card'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await f;
  });

  testWidgets('load failure shows Try again, which recovers', (tester) async {
    late Future<PaymentResult> f;
    final client = FakeOnepayClient(failLoad: true);
    await _open(tester, client: client, onFuture: (v) => f = v);
    expect(find.text("Couldn't load payment options"), findsOneWidget);
    expect(find.text('Debit or credit card'), findsNothing);

    client.failLoad = false;
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Debit or credit card'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await f;
  });

  testWidgets('shows only the methods the backend enabled', (tester) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: FakeOnepayClient(providerKeys: ['PAYCORP', 'HELAPAY', 'KOKOPAY']),
      native: false,
      onFuture: (v) => f = v,
    );
    expect(find.text('Debit or credit card'), findsOneWidget);
    expect(find.text('HelaPay'), findsOneWidget);
    expect(find.text('FriMi'), findsNothing);
    expect(find.text('Qplus'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await f;
  });

  testWidgets('PAYCORP with NTB-AMEX shows two card rows', (tester) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: FakeOnepayClient(providerKeys: ['PAYCROP', 'NTB-AMEX-LKR']),
      native: false,
      onFuture: (v) => f = v,
    );
    expect(find.text('Visa or Mastercard'), findsOneWidget);
    expect(find.text('American Express'), findsOneWidget);
    // Each row names its own cards to a screen reader.
    expect(
      find.bySemanticsLabel('Visa or Mastercard. VISA, Mastercard'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('American Express. AMEX, Discover, Diners Club'),
      findsOneWidget,
    );

    await tester.tap(find.text('American Express'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text('Card details'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Back'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await f;
  });

  testWidgets('says so when no enabled method is supported', (tester) async {
    late Future<PaymentResult> f;
    await _open(
      tester,
      client: FakeOnepayClient(providerKeys: ['KOKOPAY']),
      onFuture: (v) => f = v,
    );
    expect(find.text('No payment methods available'), findsOneWidget);
    expect(find.text('Debit or credit card'), findsNothing);

    await tester.tap(find.bySemanticsLabel('Close payment sheet'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await f;
  });
}

class _NoCardGatewayClient extends FakeOnepayClient {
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

class _FailingCardClient extends FakeOnepayClient {
  _FailingCardClient(this.kind);

  final OnepayApiErrorKind kind;

  @override
  Future<CardChargeResult> chargeCard({
    required PaymentRequest request,
    required CheckoutTransaction transaction,
    required int providerId,
    required CardDetails card,
    required bool saveCard,
  }) async => throw OnepayApiException(kind, 'Fake failure.');
}
