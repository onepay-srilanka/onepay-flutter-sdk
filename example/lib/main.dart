import 'package:flutter/material.dart';
import 'package:onepay_ipg/onepay_ipg.dart';

void main() => runApp(const ExampleApp());

class ExampleApp extends StatefulWidget {
  const ExampleApp({super.key});

  @override
  State<ExampleApp> createState() => _ExampleAppState();
}

class _ExampleAppState extends State<ExampleApp> {
  ThemeMode _mode = ThemeMode.light;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Onepay IPG example',
      debugShowCheckedModeBanner: false,
      themeMode: _mode,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF11894B),
        scaffoldBackgroundColor: const Color(0xFFE9EEEA),
        extensions: const [OnepayTokens.light],
      ),
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF11894B),
        extensions: const [OnepayTokens.dark],
      ),
      home: MerchantPage(
        dark: _mode == ThemeMode.dark,
        onDark:
            (v) => setState(() => _mode = v ? ThemeMode.dark : ThemeMode.light),
      ),
    );
  }
}

/// Sample merchant screen that sits behind the payment sheet.
class MerchantPage extends StatefulWidget {
  const MerchantPage({required this.dark, required this.onDark, super.key});

  final bool dark;
  final ValueChanged<bool> onDark;

  @override
  State<MerchantPage> createState() => _MerchantPageState();
}

/// Onepay credentials and backend, passed at build time:
/// `flutter run --dart-define-from-file=live.json` (see README.md), or one
/// `--dart-define` per value. Without `ONEPAY_ENV=production` it is the sandbox.
const _appId = String.fromEnvironment('ONEPAY_APP_ID');
const _appToken = String.fromEnvironment('ONEPAY_APP_TOKEN');

/// The two hashes your server makes (see docs/merchant-hashes.md). The demo
/// amount never changes, so one checkout hash serves every payment. A real app
/// asks its backend for a new one per payment, and never holds the hash salt.
const _checkoutHash = String.fromEnvironment('ONEPAY_CHECKOUT_HASH');
const _identityHash = String.fromEnvironment('ONEPAY_IDENTITY_HASH');
const _hasCredentials =
    _appId != '' &&
    _appToken != '' &&
    _checkoutHash != '' &&
    _identityHash != '';
const _live = String.fromEnvironment('ONEPAY_ENV') == 'production';

/// The merchant's Google merchant id (Google Pay & Wallet Console); needed for
/// live Google Pay only.
const _googlePayMerchantId = String.fromEnvironment('GOOGLE_PAY_MERCHANT_ID');

/// What the demo order costs, x 100. With live credentials this is charged.
const _amountMinor = 10000;
final _amountLabel = 'LKR ${(_amountMinor / 100).toStringAsFixed(2)}';

class _MerchantPageState extends State<MerchantPage> {
  // The loading delay makes the skeleton visible in the demo.
  final _client = FakeOnepayClient(loadDelay: const Duration(seconds: 2));
  String _last = 'No payment yet';
  bool _sandbox = false;

  Future<void> _pay() async {
    final result = await OnepayIpg.pay(
      context,
      request: PaymentRequest(
        merchantName: 'Oneticket.lk',
        // A new reference for every attempt.
        orderId: 'OT-${DateTime.now().millisecondsSinceEpoch}',
        amountMinor: _amountMinor,
        customer: const CustomerInfo(
          firstName: 'Nimal',
          lastName: 'Perera',
          phone: '+94771234567',
          email: 'nimal@example.com',
        ),
        checkoutHash: _sandbox ? _checkoutHash : null,
      ),
      config: OnepayConfig(
        // Switch on: the real Onepay backend. Otherwise the fake client.
        client: _sandbox ? null : _client,
        environment:
            _live ? OnepayEnvironment.production : OnepayEnvironment.sandbox,
        appId: _sandbox ? _appId : null,
        appToken: _sandbox ? _appToken : null,
        identityHash: _sandbox ? _identityHash : null,
        // Real Google Pay (Android) with the backend; a demo one otherwise, so
        // the button shows on every platform. Ignored while the plugin has
        // Google Pay turned off (OnepayFeatures.googlePay).
        googlePay: _sandbox,
        googlePayMerchantId:
            _googlePayMerchantId == '' ? null : _googlePayMerchantId,
        nativeWallet: _sandbox ? null : FakeNativeWallet(),
      ),
    );
    if (!mounted) return;
    setState(() {
      _last = switch (result) {
        PaymentSuccess(:final reference) => 'Paid\nReference: $reference',
        PaymentFailure(:final title) => 'Failed: $title',
        PaymentCancelled() => 'Cancelled',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        // Scrolls when a keyboard or a small screen leaves too little room;
        // otherwise the result and the button stay at the bottom.
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              sliver: SliverList.list(
                children: [
                  const Text(
                    'OneTicket.lk',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    constraints: const BoxConstraints(minHeight: 190),
                    padding: const EdgeInsets.all(18),
                    alignment: Alignment.bottomLeft,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF2B4A39), Color(0xFF0F2A1D)],
                      ),
                    ),
                    child: const Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nov 20, 2026, 7.30 PM',
                          style: TextStyle(color: Colors.white70, fontSize: 12),
                        ),
                        Text(
                          'Dambulla Live in Concert',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Dark mode'),
                    value: widget.dark,
                    onChanged: widget.onDark,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text(
                      _live ? 'Use Onepay LIVE' : 'Use Onepay sandbox',
                    ),
                    subtitle: Text(
                      !_hasCredentials
                          ? 'Needs ONEPAY_* --dart-define values'
                          : _live
                          ? 'Real money is charged'
                          : 'Calls the UAT backend',
                    ),
                    value: _sandbox,
                    onChanged:
                        _hasCredentials
                            ? (v) => setState(() => _sandbox = v)
                            : null,
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Payment succeeds'),
                    subtitle: const Text('Off: the bank declines'),
                    value: _client.outcomeSuccess,
                    onChanged:
                        (v) => setState(() => _client.outcomeSuccess = v),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Card discounts'),
                    subtitle: const Text('Sample bank offers'),
                    value: _client.cardDiscounts,
                    onChanged: (v) => setState(() => _client.cardDiscounts = v),
                  ),
                ],
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Last result: $_last'),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _pay,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(54),
                        backgroundColor: const Color(0xFF11894B),
                      ),
                      child: Text('Pay $_amountLabel'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
