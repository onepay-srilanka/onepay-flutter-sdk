import 'package:flutter/foundation.dart';

import '../features.dart';
import 'models.dart';

/// How the "Debit or credit card" row is paid.
enum CardFlow {
  /// The sheet's own card form (MPGS: `MASTERCARD`, `NTB-AMEX`).
  own,

  /// The card page is requested from the provider and shown in a web view
  /// (`PAYCORP`).
  hosted,
}

/// What the plugin shows for one checkout, derived from the provider keys the
/// backend enabled for the merchant.
///
/// Keys the plugin does not know (e.g. `KOKOPAY`) are ignored. To support a
/// new provider add its key to the lists below, or give a [WalletProvider] a
/// matching `providerKey`.
@immutable
class PaymentMethods {
  const PaymentMethods({
    required this.cardFlow,
    required this.wallets,
    required this.googlePay,
    this.ownCardProviders = const {},
    this.splitCard = false,
  });

  /// Null when no card provider is enabled (the card row is hidden).
  final CardFlow? cardFlow;

  /// Two card rows are shown: Visa and Mastercard on the provider's hosted
  /// page (`PAYCORP`), every other card on the sheet's own form (`NTB-AMEX`).
  /// [cardFlow] is [CardFlow.own] then.
  final bool splitCard;

  /// Wallet tiles to show, in the order of the host's configured wallets.
  final List<WalletProvider> wallets;

  /// Whether the backend enabled Google Pay (`GPAY-*`) and this release offers
  /// it. The button also needs a configured, ready native wallet.
  final bool googlePay;

  /// Own-form gateways the merchant has (`MASTERCARD`, `NTB-AMEX`), each with
  /// the `provider_keys` id the card service wants as `provider_id`.
  final Map<String, int> ownCardProviders;

  /// Whether the merchant can take a card routed to [gatewayType].
  bool acceptsCardGateway(String gatewayType) =>
      ownCardProviders.containsKey(gatewayType);

  /// The `provider_id` for [gatewayType], or null when the merchant has none.
  int? providerIdFor(String gatewayType) => ownCardProviders[gatewayType];

  bool get isEmpty => cardFlow == null && wallets.isEmpty && !googlePay;

  /// Keys that use the sheet's own card form. A merchant may also have a
  /// [hostedCardKeys] entry, see [splitCard].
  static const ownCardKeys = ['MASTERCARD', 'NTB-AMEX'];

  /// Keys that open the provider's hosted card page. `PAYCROP` is accepted as
  /// a spelling variant.
  static const hostedCardKeys = ['PAYCORP', 'PAYCROP'];

  /// Prefix of Google Pay keys (`GPAY-LKR`, …).
  static const googlePayPrefix = 'GPAY';

  /// Matches [keys] against what the plugin supports. [supportedWallets] is
  /// the host's list of wallet tiles; only those the backend enabled show.
  factory PaymentMethods.resolve(
    List<ProviderKey> keys, {
    required List<WalletProvider> supportedWallets,
  }) {
    final names = {for (final k in keys) k.normalized};
    bool anyContains(List<String> needles) =>
        names.any((n) => needles.any(n.contains));

    final CardFlow? card =
        anyContains(ownCardKeys)
            ? CardFlow.own
            : anyContains(hostedCardKeys)
            ? CardFlow.hosted
            : null;

    // With MASTERCARD the own form takes Visa and Mastercard itself.
    final split =
        anyContains(hostedCardKeys) &&
        anyContains(const ['NTB-AMEX']) &&
        !anyContains(const ['MASTERCARD']);

    return PaymentMethods(
      cardFlow: card,
      splitCard: split,
      ownCardProviders: {
        for (final g in ownCardKeys)
          for (final k in keys)
            if (k.normalized.contains(g)) g: k.id,
      },
      wallets: [
        for (final w in supportedWallets)
          if (names.contains(w.providerKey.toUpperCase())) w,
      ],
      googlePay:
          OnepayFeatures.googlePay &&
          names.any((n) => n.startsWith(googlePayPrefix)),
    );
  }
}
