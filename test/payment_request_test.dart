import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/util/card_input.dart';

const _customer = CustomerInfo(
  firstName: 'Nimal',
  lastName: 'Perera',
  phone: '+94771234567',
  email: 'nimal@example.com',
);

/// Builds a request; debug builds assert on invalid amount, currency, orderId.
PaymentRequest _req({
  int amountMinor = 202010,
  String currency = 'LKR',
  String orderId = 'OT-88213456',
  CustomerInfo customer = _customer,
}) => PaymentRequest(
  merchantName: 'M',
  orderId: orderId,
  amountMinor: amountMinor,
  currency: currency,
  customer: customer,
);

PaymentRequest _fromDouble(double amount) => PaymentRequest.fromDouble(
  merchantName: 'OneTicket.lk',
  orderId: 'OT-88213456',
  amount: amount,
  customer: _customer,
);

List<String> _fields({
  int amountMinor = 202010,
  String currency = 'LKR',
  String orderId = 'OT-88213456',
}) => PaymentRequest.validateFields(
  orderId: orderId,
  amountMinor: amountMinor,
  currency: currency,
);

void main() {
  group('PaymentRequest.fromDouble', () {
    test('converts decimals to minor units', () {
      expect(_fromDouble(2020.10).amountMinor, 202010);
      expect(_fromDouble(2020).amountMinor, 202000);
      expect(_fromDouble(100.05).amountMinor, 10005);
      expect(_fromDouble(100.5).amountMinor, 10050);
    });

    test('rounds instead of truncating float error', () {
      // (128.14 * 100).toInt() is 12813; rounding gives the intended 12814.
      expect((128.14 * 100).toInt(), 12813);
      expect(_fromDouble(128.14).amountMinor, 12814);
      expect(_fromDouble(1999.99).amountMinor, 199999);
    });

    test('keeps the other fields and defaults currency to LKR', () {
      final r = _fromDouble(1000);
      expect(r.merchantName, 'OneTicket.lk');
      expect(r.orderId, 'OT-88213456');
      expect(r.currency, 'LKR');
      expect(r.customer, _customer);
    });

    test('rejects non-positive and non-finite amounts', () {
      expect(() => _fromDouble(0), throwsAssertionError);
      expect(() => _fromDouble(-1), throwsAssertionError);
      expect(() => _fromDouble(double.nan), throwsAssertionError);
      expect(() => _fromDouble(double.infinity), throwsAssertionError);
    });
  });

  group('constructor asserts (debug builds / const requests)', () {
    test('accept the boundaries', () {
      expect(_req(amountMinor: 10000), isA<PaymentRequest>());
      expect(_req(amountMinor: 9999999999), isA<PaymentRequest>());
      expect(_req(currency: 'USD', amountMinor: 100), isA<PaymentRequest>());
      expect(_req(orderId: '1234567890'), isA<PaymentRequest>());
      expect(_req(orderId: '1' * 21), isA<PaymentRequest>());
    });

    test('reject zero and negative amounts', () {
      expect(() => _req(amountMinor: 0), throwsAssertionError);
      expect(() => _req(amountMinor: -5), throwsAssertionError);
    });

    test('reject amounts below the minimum', () {
      expect(() => _req(amountMinor: 9999), throwsAssertionError);
      expect(
        () => _req(currency: 'USD', amountMinor: 99),
        throwsAssertionError,
      );
    });

    test('reject amounts above the maximum', () {
      expect(() => _req(amountMinor: 10000000000), throwsAssertionError);
    });

    test('reject unsupported currencies', () {
      expect(() => _req(currency: 'XYZ'), throwsAssertionError);
      expect(() => _req(currency: 'lkr'), throwsAssertionError);
    });

    test('accept every supported currency', () {
      // Guards the hand-written currency list in the constructor assert
      // against drifting from PaymentRequest.supportedCurrencies.
      for (final code in PaymentRequest.supportedCurrencies) {
        expect(_req(currency: code), isA<PaymentRequest>(), reason: code);
      }
    });

    test('reject orderId outside 10-21 characters', () {
      expect(() => _req(orderId: '123456789'), throwsAssertionError);
      expect(() => _req(orderId: '1' * 22), throwsAssertionError);
      expect(() => _req(orderId: ''), throwsAssertionError);
    });
  });

  group('validate (runs in release builds too)', () {
    test('a valid request has no problems', () {
      expect(_req().validate(), isEmpty);
      expect(_fields(), isEmpty);
    });

    test('LKR minimum is 100.00', () {
      expect(_fields(amountMinor: 9999), hasLength(1));
      expect(_fields(amountMinor: 10000), isEmpty);
    });

    test('other currencies have a minimum of 1.00', () {
      expect(_fields(currency: 'USD', amountMinor: 99), hasLength(1));
      expect(_fields(currency: 'USD', amountMinor: 100), isEmpty);
    });

    test('maximum is 99,999,999.99', () {
      expect(_fields(amountMinor: 9999999999), isEmpty);
      expect(_fields(amountMinor: 10000000000), hasLength(1));
    });

    test('rejects unsupported currencies', () {
      expect(_fields(currency: 'XYZ'), hasLength(1));
      expect(_fields(currency: 'lkr'), hasLength(1));
    });

    test('orderId must be 10-21 characters and not blank', () {
      expect(_fields(orderId: '123456789'), hasLength(1));
      expect(_fields(orderId: '1234567890'), isEmpty);
      expect(_fields(orderId: '1' * 21), isEmpty);
      expect(_fields(orderId: '1' * 22), hasLength(1));
      expect(_fields(orderId: ' ' * 12), hasLength(1));
    });

    test('reports every problem at once', () {
      expect(_fields(amountMinor: 50, orderId: 'short'), hasLength(2));
    });

    test('customer fields must not be blank and email must be valid', () {
      const bad = CustomerInfo(
        firstName: ' ',
        lastName: '',
        phone: '',
        email: 'not-an-email',
      );
      expect(bad.validate(), hasLength(4));
      expect(_req(customer: bad).validate(), hasLength(4));
    });
  });

  test('amountMinor round-trips to the decimal amount and display string', () {
    final r = _req(amountMinor: 202010);
    expect(r.amount, 2020.10);
    expect(formatMoney(r.amountMinor, r.currency), 'LKR 2,020.10');
  });
}
