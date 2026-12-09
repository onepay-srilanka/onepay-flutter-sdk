import '../util/card_input.dart';

/// Which MPGS gateway handles a card, and the labels the card service expects.
///
/// Visa and Mastercard go to `MASTERCARD`; every other card goes to
/// `NTB-AMEX` (the card service calls those cards "Amex").
class CardRoute {
  const CardRoute._({
    required this.gatewayType,
    required this.cardType,
    required this.cardBrand,
  });

  /// `MASTERCARD` or `NTB-AMEX`; also the provider key the merchant needs.
  final String gatewayType;

  /// `MASTERCARD` or `NTB`.
  final String cardType;

  /// `Visa`, `MasterCard` or `Amex`.
  final String cardBrand;

  static const _visa = CardRoute._(
    gatewayType: 'MASTERCARD',
    cardType: 'MASTERCARD',
    cardBrand: 'Visa',
  );
  static const _mastercard = CardRoute._(
    gatewayType: 'MASTERCARD',
    cardType: 'MASTERCARD',
    cardBrand: 'MasterCard',
  );
  static const _other = CardRoute._(
    gatewayType: 'NTB-AMEX',
    cardType: 'NTB',
    cardBrand: 'Amex',
  );

  static CardRoute forBrand(CardBrand? brand) => switch (brand) {
    CardBrand.visa => _visa,
    CardBrand.mastercard => _mastercard,
    _ => _other,
  };

  /// Routes by the card number's brand.
  static CardRoute forNumber(String number) =>
      forBrand(CardBrand.detect(number));
}
