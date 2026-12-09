import 'package:flutter/foundation.dart';

import '../util/card_input.dart';
import 'onepay_api_exception.dart';

/// Whether the typed card belongs to a discount.
enum DiscountCardMatch {
  /// Too few digits to tell, or the discount lists no card ranges.
  unchecked,
  matches,

  /// The card is outside the discount; it cannot be paid at the lower price.
  mismatch,
}

/// One bank offer this payment is eligible for.
@immutable
class CardDiscount {
  const CardDiscount({
    required this.discountId,
    required this.bankName,
    required this.percentage,
    required this.amountBeforeMinor,
    required this.amountAfterMinor,
    this.bankId = 0,
    this.bankLogo,
    this.bins = const [],
    this.cardType = '',
    this.paymentMethod = '',
  });

  final String discountId;
  final int bankId;
  final String bankName;

  /// https address of the bank's logo, or null (initials are shown instead).
  final Uri? bankLogo;
  final num percentage;
  final int amountBeforeMinor;
  final int amountAfterMinor;

  /// Leading digits of the cards in the offer (6 or 8 digits).
  final List<String> bins;

  /// `CREDIT` or `DEBIT`.
  final String cardType;

  /// `VISA`, `MASTERCARD` or `AMEX`.
  final String paymentMethod;

  /// "10" or "12.5".
  String get percentLabel => formatPercent(percentage);

  /// "Visa credit card".
  String get cardLabel {
    final network = switch (paymentMethod.trim().toUpperCase()) {
      'VISA' => 'Visa',
      'MASTERCARD' => 'Mastercard',
      'AMEX' => 'Amex',
      _ => paymentMethod.trim(),
    };
    final words = [
      if (network.isNotEmpty) network,
      if (cardType.trim().isNotEmpty) cardType.trim().toLowerCase(),
      'card',
    ].join(' ');
    return words[0].toUpperCase() + words.substring(1);
  }

  /// Two letters for the bank's mark when it has no logo.
  String get initials {
    final words = bankName
        .split(RegExp(r'[^A-Za-z0-9]+'))
        .where((w) => w.isNotEmpty);
    return words.take(2).map((w) => w[0]).join().toUpperCase();
  }

  /// Reads the eligible discounts. Entries without an id or an amount cannot be
  /// offered and are skipped. Throws [OnepayApiException] when `data` is not a
  /// list.
  static List<CardDiscount> listFromResponse(Map<String, Object?> json) {
    final data = json['data'];
    if (data is! List<Object?>) {
      throw const OnepayApiException(
        OnepayApiErrorKind.invalid,
        'Eligible discounts response had no data list.',
      );
    }
    final discounts = <CardDiscount>[];
    for (final item in data) {
      if (item is! Map<String, Object?>) continue;
      final id = _text(item['discount_id']);
      final before = _minor(item['amount_before_discount']);
      final after = _minor(item['amount_after_discount']);
      final percentage = _number(item['discount_percentage']);
      if (id.isEmpty || before == null || after == null || percentage == null) {
        continue;
      }
      final name = _text(item['bank_name']);
      final logo = Uri.tryParse(_text(item['bank_logo']));
      discounts.add(
        CardDiscount(
          discountId: id,
          bankId: _number(item['bank_id'])?.toInt() ?? 0,
          bankName: name.isNotEmpty ? name : _text(item['bank_official_name']),
          bankLogo:
              logo != null && logo.scheme == 'https' && logo.host.isNotEmpty
                  ? logo
                  : null,
          percentage: percentage,
          amountBeforeMinor: before,
          amountAfterMinor: after,
          bins: _bins(item['bins']),
          cardType: _text(item['card_type']),
          paymentMethod: _text(item['payment_method']),
        ),
      );
    }
    return discounts;
  }
}

/// The discount the backend applied to the transaction.
@immutable
class AppliedDiscount {
  const AppliedDiscount({
    required this.discountId,
    required this.totalPayableMinor,
    required this.discountMinor,
    this.percentage,
    this.bins = const [],
  });

  final String discountId;

  /// What the customer pays now.
  final int totalPayableMinor;

  /// What the customer saves.
  final int discountMinor;
  final num? percentage;

  /// Leading digits of the cards that may pay at the lower price.
  final List<String> bins;

  /// Reads the apply response. Throws [OnepayApiException] when the new total
  /// is missing: the sheet never works it out by itself.
  factory AppliedDiscount.fromResponse(Map<String, Object?> json) {
    final data = json['data'];
    final total =
        data is Map<String, Object?>
            ? _minor(data['total_payable_amount'])
            : null;
    if (data is! Map<String, Object?> || total == null) {
      throw const OnepayApiException(
        OnepayApiErrorKind.invalid,
        'Apply discount response had no total_payable_amount.',
      );
    }
    return AppliedDiscount(
      discountId: _text(data['discount_id']),
      totalPayableMinor: total,
      discountMinor: _minor(data['discount_amount']) ?? 0,
      percentage: _number(data['discount_percentage']),
      bins: _bins(data['bank_bins']),
    );
  }
}

/// Reads the reset response: the total to pay, in minor units. Throws
/// [OnepayApiException] when it is missing or the discount is still on.
int totalFromResetResponse(Map<String, Object?> json) {
  final data = json['data'];
  if (data is Map<String, Object?> && data['is_discount'] != true) {
    final total = _minor(data['total_payable_amount']);
    if (total != null) return total;
  }
  throw const OnepayApiException(
    OnepayApiErrorKind.invalid,
    'Reset discount response did not confirm the full amount.',
  );
}

/// Digits needed before a card is judged: the shortest range the backend uses.
const _minBinDigits = 6;

/// Whether [cardNumber] is in one of [bins].
DiscountCardMatch matchDiscountCard(String cardNumber, List<String> bins) {
  final digits = digitsOnly(cardNumber);
  if (bins.isEmpty) return DiscountCardMatch.unchecked;
  if (digits.length < _minBinDigits) return DiscountCardMatch.unchecked;
  if (bins.any(digits.startsWith)) return DiscountCardMatch.matches;
  // Six digits typed may still grow into an eight-digit range.
  if (bins.any((b) => b.startsWith(digits))) return DiscountCardMatch.unchecked;
  return DiscountCardMatch.mismatch;
}

/// "10" for 10 and 10.0, "12.5" for 12.5.
String formatPercent(num value) =>
    value == value.roundToDouble() ? '${value.round()}' : '$value';

// The API sends some numbers as text ("10", "1000"), so both are accepted.
num? _number(Object? v) => switch (v) {
  num() when v.isFinite => v,
  String() => num.tryParse(v.replaceAll(',', '').trim()),
  _ => null,
};

int? _minor(Object? v) {
  final n = _number(v);
  return n == null || n < 0 ? null : (n * 100).round();
}

String _text(Object? v) => switch (v) {
  String() => v.trim(),
  num() => '$v',
  _ => '',
};

List<String> _bins(Object? v) => [
  if (v is List<Object?>)
    for (final b in v)
      if (digitsOnly(_text(b)) case final d when d.isNotEmpty) d,
];
