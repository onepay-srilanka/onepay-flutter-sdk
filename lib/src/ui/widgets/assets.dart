import '../../util/card_input.dart';

/// Image assets bundled with the SDK.
abstract final class OnepayAssets {
  static const package = 'onepay_ipg';

  static const googlePay = 'assets/images/pay/google_pay.png';

  static const frimi = 'assets/images/wallets/frimi.png';
  static const qplus = 'assets/images/wallets/qplus.png';
  static const helapay = 'assets/images/wallets/helapay.jpeg';

  static String cardBrand(CardBrand brand) => switch (brand) {
    CardBrand.visa => 'assets/images/cards/visa.svg',
    CardBrand.mastercard => 'assets/images/cards/mastercard.svg',
    CardBrand.amex => 'assets/images/cards/amex.svg',
    CardBrand.diners => 'assets/images/cards/diners.svg',
    CardBrand.discover => 'assets/images/cards/discover.svg',
  };
}
