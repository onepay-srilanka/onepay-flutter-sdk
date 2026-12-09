import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/src/api/checkout_hash.dart';

String _hash({
  String appId = 'APP',
  String currency = 'LKR',
  double amount = 100,
  String salt = 'salt',
}) => buildCheckoutHash(
  appId: appId,
  currency: currency,
  amount: amount,
  salt: salt,
);

void main() {
  test(
    'is sha256 of app_id + currency + str(amount) + salt, lowercase hex',
    () {
      expect(
        _hash(),
        sha256.convert(utf8.encode('APPLKR100.00salt')).toString(),
      );
    },
  );

  test('changes with every input', () {
    final base = _hash();
    expect(_hash(appId: 'APP2'), isNot(base));
    expect(_hash(currency: 'USD'), isNot(base));
    expect(_hash(amount: 100.5), isNot(base));
    expect(
      _hash(amount: 2020.5),
      sha256.convert(utf8.encode('APPLKR2020.50salt')).toString(),
    );
    expect(_hash(salt: 'other'), isNot(base));
    expect(base, hasLength(64));
  });
}
