import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/src/ui/widgets/components.dart';
import 'package:onepay_ipg/src/util/card_input.dart';

void main() {
  group('CardBrand.detect', () {
    test('matches canvas rules', () {
      expect(CardBrand.detect(''), isNull);
      expect(CardBrand.detect('4'), CardBrand.visa);
      expect(CardBrand.detect('5105'), CardBrand.mastercard);
      expect(CardBrand.detect('2221'), CardBrand.mastercard);
      expect(CardBrand.detect('34'), CardBrand.amex);
      expect(CardBrand.detect('37'), CardBrand.amex);
      expect(CardBrand.detect('36'), CardBrand.diners);
      expect(CardBrand.detect('6011'), CardBrand.discover);
      expect(CardBrand.detect('9'), isNull);
    });
  });

  group('formatting', () {
    test('card number in groups of four, max 19 digits', () {
      expect(formatCardNumber('4242424242424242'), '4242 4242 4242 4242');
      expect(formatCardNumber('42424'), '4242 4');
      expect(formatCardNumber('1' * 25).replaceAll(' ', '').length, 19);
    });

    test('expiry', () {
      expect(formatExpiry('1'), '1');
      expect(formatExpiry('12'), '12');
      expect(formatExpiry('1228'), '12 / 28');
      expect(formatExpiry('12 / 289'), '12 / 28');
    });

    test('phone', () {
      expect(formatPhone('771234567'), '77 123 4567');
      expect(formatPhone('0771234567'), '77 123 4567');
      expect(formatPhone('77'), '77');
    });

    test('amount number and chip font size steps', () {
      expect(formatAmount(202000), '2,020.00');
      // The canvas's four sample amounts: 6, 8, 10 and 13 digits.
      expect(AmountChip.amountFontSize('2,020.00'), 30);
      expect(AmountChip.amountFontSize('185,400.00'), 30);
      expect(AmountChip.amountFontSize('12,450,000.00'), 26);
      expect(AmountChip.amountFontSize('1,234,567,890.50'), 22);
    });

    test('money', () {
      expect(formatMoney(202000, 'LKR'), 'LKR 2,020.00');
      expect(formatMoney(5, 'LKR'), 'LKR 0.05');
      expect(formatMoney(123456789, 'USD'), 'USD 1,234,567.89');
    });
  });

  group('validation', () {
    test('luhn', () {
      expect(passesLuhn('4242 4242 4242 4242'), isTrue);
      expect(passesLuhn('4242 4242 4242 4241'), isFalse);
      expect(passesLuhn('4'), isFalse);
    });

    test('expiry validity', () {
      final now = DateTime(2026, 11, 19);
      expect(isExpiryValid('11 / 26', now: now), isTrue);
      expect(isExpiryValid('10 / 26', now: now), isFalse);
      expect(isExpiryValid('13 / 30', now: now), isFalse);
      expect(isExpiryValid('12 / 2', now: now), isFalse);
    });
  });
}
