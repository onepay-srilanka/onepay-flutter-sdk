import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Hash sent as the `hash` field of the create-checkout body: SHA-256, as
/// lowercase hex, of `app_id + currency + str(amount) + salt`.
///
/// The backend hashes `str(amount)` of a two-decimal Decimal, so [amount] is
/// written with two decimals (`100.00`).
String buildCheckoutHash({
  required String appId,
  required String currency,
  required double amount,
  required String salt,
}) =>
    sha256
        .convert(
          utf8.encode('$appId$currency${amount.toStringAsFixed(2)}$salt'),
        )
        .toString();
