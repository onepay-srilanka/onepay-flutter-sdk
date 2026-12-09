import 'dart:convert';

import '../api/models.dart';
import 'messages.g.dart';

/// Builds the Google Pay requests from the backend's [GooglePaySetup], the
/// same way the web gateway does.
abstract final class GooglePayRequests {
  /// Cards the Onepay MPGS gateway takes through Google Pay.
  static const allowedCardNetworks = ['VISA', 'MASTERCARD'];
  static const allowedAuthMethods = ['PAN_ONLY', 'CRYPTOGRAM_3DS'];

  /// Google Pay's country for Onepay merchants.
  static const countryCode = 'LK';

  static Map<String, Object?> _card({required bool forPayment}) => {
    'type': 'CARD',
    'parameters': {
      'allowedAuthMethods': allowedAuthMethods,
      'allowedCardNetworks': allowedCardNetworks,
      // The card service skips 3-D Secure only when Google vouches for the
      // card holder; without these details it always asks the bank.
      if (forPayment) 'assuranceDetailsRequired': true,
    },
  };

  static String isReadyToPay() => jsonEncode({
    'apiVersion': 2,
    'apiVersionMinor': 0,
    'allowedPaymentMethods': [_card(forPayment: false)],
  });

  static String paymentData(
    GooglePaySetup setup, {
    required int amountMinor,
    required String currency,
  }) {
    final whole = amountMinor ~/ 100;
    final cents = (amountMinor % 100).toString().padLeft(2, '0');
    return jsonEncode({
      'apiVersion': 2,
      'apiVersionMinor': 0,
      'allowedPaymentMethods': [
        {
          ..._card(forPayment: true),
          'tokenizationSpecification': {
            'type': 'PAYMENT_GATEWAY',
            'parameters': {
              'gateway': setup.gateway,
              'gatewayMerchantId': setup.gatewayMerchantId,
              // 'gatewayMerchantId': 'MPGS00000289',
            },
          },
        },
      ],
      'merchantInfo': {
        'merchantName': setup.merchantName,
        if (setup.merchantId != null) 'merchantId': setup.merchantId,
      },
      'transactionInfo': {
        'totalPriceStatus': 'FINAL',
        'totalPrice': '$whole.$cents',
        'currencyCode': currency,
        'countryCode': countryCode,
      },
    });
  }
}

/// Result of the native wallet sheet.
sealed class NativeWalletOutcome {
  const NativeWalletOutcome();
}

final class NativeWalletToken extends NativeWalletOutcome {
  const NativeWalletToken(this.paymentDataJson);
  final String paymentDataJson;
}

final class NativeWalletCancelled extends NativeWalletOutcome {
  const NativeWalletCancelled();
}

final class NativeWalletFailed extends NativeWalletOutcome {
  const NativeWalletFailed(this.message);
  final String message;
}

/// Gateway to Google Pay. The values come from the backend ([GooglePaySetup]).
abstract interface class NativeWallet {
  /// Display name used for "Confirming with {label}" and receipts.
  String get label;

  /// Whether the device can pay in [setup]'s Google Pay environment.
  Future<bool> isReady(GooglePaySetup setup);

  Future<NativeWalletOutcome> request(
    GooglePaySetup setup, {
    required int amountMinor,
    required String currency,
  });
}

/// Google Pay through the Android plugin. iOS reports it as unavailable.
class PlatformNativeWallet implements NativeWallet {
  PlatformNativeWallet({OnepayIpgHostApi? api})
    : _api = api ?? OnepayIpgHostApi();

  final OnepayIpgHostApi _api;

  static NativeWalletEnvironment _env(GooglePaySetup setup) =>
      setup.production
          ? NativeWalletEnvironment.production
          : NativeWalletEnvironment.production;

  @override
  String get label => 'Google Pay';

  @override
  Future<bool> isReady(GooglePaySetup setup) async {
    try {
      return await _api.isNativeWalletReady(
        _env(setup),
        GooglePayRequests.isReadyToPay(),
      );
    } on Object {
      return false;
    }
  }

  @override
  Future<NativeWalletOutcome> request(
    GooglePaySetup setup, {
    required int amountMinor,
    required String currency,
  }) async {
    try {
      final result = await _api.requestNativeWallet(
        _env(setup),
        GooglePayRequests.paymentData(
          setup,
          amountMinor: amountMinor,
          currency: currency,
        ),
      );
      switch (result.status) {
        case NativeWalletStatus.success:
          final json = result.paymentDataJson;
          return json == null
              ? const NativeWalletFailed('Empty payment data')
              : NativeWalletToken(json);
        case NativeWalletStatus.cancelled:
          return const NativeWalletCancelled();
        case NativeWalletStatus.unavailable:
        case NativeWalletStatus.error:
          return NativeWalletFailed(
            result.errorMessage ?? 'Google Pay is unavailable',
          );
      }
    } on Object catch (e) {
      return NativeWalletFailed(e.toString());
    }
  }
}

/// Always-ready Google Pay for demos and tests. Answers with a PaymentData in
/// Google's shape (made-up token, Visa ending 1111).
class FakeNativeWallet implements NativeWallet {
  FakeNativeWallet({
    this.ready = true,
    this.delay = const Duration(milliseconds: 600),
    this.outcome,
  });

  final bool ready;
  final Duration delay;

  /// What [request] answers; a sample token when null.
  final NativeWalletOutcome? outcome;

  /// The setups [request] was called with.
  final List<GooglePaySetup> requests = [];

  static final String samplePaymentData = jsonEncode({
    'apiVersion': 2,
    'apiVersionMinor': 0,
    'paymentMethodData': {
      'type': 'CARD',
      'description': 'Visa •••• 1111',
      'info': {
        'cardNetwork': 'VISA',
        'cardDetails': '1111',
        'assuranceDetails': {
          'accountVerified': true,
          'cardHolderAuthenticated': false,
        },
      },
      'tokenizationData': {
        'type': 'PAYMENT_GATEWAY',
        'token':
            '{"signature":"fake","protocolVersion":"ECv2","signedMessage":"fake"}',
      },
    },
  });

  @override
  String get label => 'Google Pay';

  @override
  Future<bool> isReady(GooglePaySetup setup) async => ready;

  @override
  Future<NativeWalletOutcome> request(
    GooglePaySetup setup, {
    required int amountMinor,
    required String currency,
  }) async {
    requests.add(setup);
    await Future<void>.delayed(delay);
    return outcome ?? NativeWalletToken(samplePaymentData);
  }
}
