import 'package:flutter/painting.dart' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/features.dart';

PaymentMethods _resolve(
  List<String> keys, {
  List<WalletProvider> wallets = WalletProvider.defaults,
}) => PaymentMethods.resolve([
  for (var i = 0; i < keys.length; i++) ProviderKey(id: i, key: keys[i]),
], supportedWallets: wallets);

void main() {
  // These tests cover Google Pay, which a release may still have turned off.
  setUpAll(() => OnepayFeatures.googlePay = true);
  tearDownAll(() => OnepayFeatures.googlePay = false);

  test('the sample response: own card, three wallets, Google Pay', () {
    final m = _resolve([
      'MASTERCARD',
      'FRIMI',
      'HELAPAY',
      'Q-PLUS',
      'KOKOPAY',
      'GPAY-LKR',
    ]);
    expect(m.cardFlow, CardFlow.own);
    // Order follows the host's wallet list, not the response.
    expect(m.wallets, [
      WalletProvider.frimi,
      WalletProvider.qplus,
      WalletProvider.helapay,
    ]);
    expect(m.googlePay, isTrue);
  });

  test('NTB-AMEX uses the own card form like MASTERCARD', () {
    expect(_resolve(['NTB-AMEX']).cardFlow, CardFlow.own);
  });

  test('PAYCORP (or PAYCROP) opens the hosted card page', () {
    expect(_resolve(['PAYCORP']).cardFlow, CardFlow.hosted);
    expect(_resolve(['PAYCROP']).cardFlow, CardFlow.hosted);
    expect(_resolve(['PAYCORP', 'FRIMI']).wallets, [WalletProvider.frimi]);
  });

  test('PAYCORP with NTB-AMEX splits the card row', () {
    final m = _resolve(['PAYCROP', 'FRIMI', 'NTB-AMEX-LKR', 'Q-PLUS']);
    expect(m.splitCard, isTrue);
    expect(m.cardFlow, CardFlow.own);
  });

  test('the card row is not split without both of them', () {
    expect(_resolve(['PAYCORP']).splitCard, isFalse);
    expect(_resolve(['NTB-AMEX']).splitCard, isFalse);
    expect(_resolve(['PAYCORP', 'MASTERCARD', 'NTB-AMEX']).splitCard, isFalse);
  });

  test('matching ignores case and surrounding spaces', () {
    final m = _resolve([' mastercard ', 'q-plus']);
    expect(m.cardFlow, CardFlow.own);
    expect(m.wallets, [WalletProvider.qplus]);
  });

  test('keys the plugin does not know are ignored', () {
    final m = _resolve(['KOKOPAY']);
    expect(m.isEmpty, isTrue);
  });

  test('a wallet without a backend key is hidden', () {
    final m = _resolve(['MASTERCARD', 'FRIMI']);
    expect(m.wallets, [WalletProvider.frimi]);
    expect(m.googlePay, isFalse);
  });

  test('a custom wallet matches its providerKey', () {
    const sampath = WalletProvider(
      id: 'sampath',
      name: 'Sampath Vishwa',
      mark: 'S',
      background: Color(0xFF000000),
      foreground: Color(0xFFFFFFFF),
      providerKey: 'SAMPATH-VISHWA',
    );
    final m = _resolve(['SAMPATH-VISHWA'], wallets: [sampath]);
    expect(m.wallets, [sampath]);
  });
}
