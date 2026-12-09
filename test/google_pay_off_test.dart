import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/controller/payment_controller.dart';
import 'package:onepay_ipg/src/features.dart';

const _request = PaymentRequest(
  merchantName: 'OneTicket.lk',
  orderId: 'OT-88213456',
  amountMinor: 10000,
  customer: CustomerInfo(
    firstName: 'Nimal',
    lastName: 'Perera',
    phone: '+94771234567',
    email: 'nimal@example.com',
  ),
);

class _CountingWallet implements NativeWallet {
  int calls = 0;

  @override
  String get label => 'Google Pay';

  @override
  Future<bool> isReady(GooglePaySetup setup) async {
    calls++;
    return true;
  }

  @override
  Future<NativeWalletOutcome> request(
    GooglePaySetup setup, {
    required int amountMinor,
    required String currency,
  }) async {
    calls++;
    return const NativeWalletCancelled();
  }
}

/// This release ships with Google Pay turned off, whatever the backend sends.
void main() {
  test('Google Pay is off in this release', () {
    expect(OnepayFeatures.googlePay, isFalse);
  });

  test('a GPAY provider from the backend is ignored', () {
    final methods = PaymentMethods.resolve(const [
      ProviderKey(id: 1, key: 'MASTERCARD'),
      ProviderKey(id: 6, key: 'GPAY-LKR'),
    ], supportedWallets: WalletProvider.defaults);
    expect(methods.googlePay, isFalse);
    expect(methods.cardFlow, CardFlow.own);
  });

  test('a merchant with only Google Pay has no methods to offer', () {
    final methods = PaymentMethods.resolve(const [
      ProviderKey(id: 6, key: 'GPAY-LKR'),
    ], supportedWallets: WalletProvider.defaults);
    expect(methods.isEmpty, isTrue);
  });

  test('googlePay: true shows no button and never asks the device', () {
    fakeAsync((async) {
      final wallet = _CountingWallet();
      final c = PaymentController(
        request: _request,
        config: OnepayConfig(
          client: FakeOnepayClient(),
          googlePay: true,
          googlePayMerchantId: 'BCR2DN4TEST',
          nativeWallet: wallet,
          debugLogs: false,
        ),
      )..init();
      async.flushMicrotasks();
      expect(c.methodsReady, isTrue);
      expect(c.paymentOptions?.googlePay, isNotNull);
      expect(c.methods.googlePay, isFalse);
      expect(c.nativeWalletShown, isFalse);
      c.payWithNativeWallet();
      async.elapse(const Duration(seconds: 1));
      expect(wallet.calls, 0);
      expect(c.step, PaymentStep.methods);
      c.dispose();
    });
  });
}
