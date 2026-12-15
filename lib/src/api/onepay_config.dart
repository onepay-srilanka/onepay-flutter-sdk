import 'package:flutter/foundation.dart';

import '../platform/native_wallet.dart';
import '../theme/onepay_tokens.dart';
import 'models.dart';
import 'onepay_api_exception.dart';
import 'onepay_client.dart';
import 'onepay_environment.dart';
import 'onepay_http_client.dart';

/// SDK configuration for one payment.
class OnepayConfig {
  OnepayConfig({
    OnepayClient? client,
    this.environment = OnepayEnvironment.sandbox,
    this.appId,
    this.appToken,
    this.identityHash,
    this.debugLogs = kDebugMode,
    this.googlePay = false,
    this.googlePayMerchantId,
    NativeWallet? nativeWallet,
    this.wallets = WalletProvider.defaults,
    this.tokens,
    this.themeMode = OnepayThemeMode.system,
    this.walletApprovalTimeout = const Duration(minutes: 2),
    this.successAutoCloseDelay = const Duration(seconds: 4),
    this.failureAutoCloseDelay = const Duration(seconds: 6),
    this.onScanCard,
    this.onSaveReceipt,
    this.allowCardSaving = false,
  }) : assert(
         client != null ||
             (appId != null && appToken != null && identityHash != null),
         'Provide a client, or appId, appToken and identityHash.',
       ),
       _client = client,
       _nativeWallet = nativeWallet;

  /// Backend the SDK talks to. Use [OnepayEnvironment.sandbox] while
  /// integrating and [OnepayEnvironment.production] for live payments.
  final OnepayEnvironment environment;

  /// Merchant app id issued by Onepay.
  final String? appId;

  /// Merchant app token issued by Onepay.
  final String? appToken;

  /// Identifies this app to Onepay without sending its package name / bundle
  /// id: lowercase hex HMAC-SHA256, keyed with your hash salt, of
  /// `onepay-sdk-id|<platform>|<package name or bundle id>`.
  ///
  /// Create it on your server (or once per build, offline) and pass it in
  /// with `--dart-define`; one per platform and flavour. The salt itself must
  /// never go into the app. See `docs/merchant-hashes.md`.
  final String? identityHash;

  /// Print API requests and responses (secrets redacted). Debug builds only
  /// by default; only applies to the client built from the credentials.
  final bool debugLogs;

  final OnepayClient? _client;
  OnepayClient? _built;

  /// The backend implementation: the supplied `client`, otherwise an
  /// [OnepayHttpClient] built from [environment] and the credentials.
  OnepayClient get client => _client ?? (_built ??= _buildHttpClient());

  OnepayClient _buildHttpClient() {
    final id = appId;
    final token = appToken;
    final identity = identityHash;
    if (id == null || token == null || identity == null) {
      throw const OnepayApiException(
        OnepayApiErrorKind.configuration,
        'appId, appToken and identityHash are required.',
      );
    }
    return OnepayHttpClient(
      environment: environment,
      appId: id,
      appToken: token,
      identityHash: identity,
      debugLogs: debugLogs,
    );
  }

  /// Offer Google Pay (Android) when Onepay has enabled it for the merchant.
  /// Onepay's values come with each checkout; live payments also need
  /// [googlePayMerchantId].
  ///
  /// Not available yet: this version ignores it until Google approves Google
  /// Pay for production.
  final bool googlePay;

  /// The merchant's own Google merchant id (`BCR2DN…`, from the Google Pay &
  /// Wallet Console where Google approved this app). Google requires it for
  /// live payments: without it Google Pay is hidden for live transactions.
  /// Sandbox transactions use Google's TEST environment and don't need it.
  final String? googlePayMerchantId;

  final NativeWallet? _nativeWallet;
  NativeWallet? _platformWallet;

  /// The Google Pay integration: the one passed in (tests, demos), otherwise
  /// the platform's when [googlePay] is on. When null the button and the "or
  /// pay with" divider are hidden.
  NativeWallet? get nativeWallet =>
      _nativeWallet ??
      (googlePay ? (_platformWallet ??= PlatformNativeWallet()) : null);

  /// Wallet tiles shown under the card row (three fit the grid).
  final List<WalletProvider> wallets;

  /// Override the design tokens. When null the ambient `ThemeExtension` or the
  /// built-in light/dark tokens are used according to [themeMode].
  final OnepayTokens? tokens;
  final OnepayThemeMode themeMode;

  /// How long the customer has to approve in their wallet app.
  final Duration walletApprovalTimeout;

  /// The success screen closes itself after this delay. Null keeps it open.
  final Duration? successAutoCloseDelay;

  /// The failed screen closes itself after this delay, returning the failure
  /// to the merchant. Null keeps it open. A payment that could not be
  /// confirmed always stays open so the customer can read why.
  final Duration? failureAutoCloseDelay;

  /// Shows "Scan card" when provided. Return card number/expiry or null.
  final Future<ScannedCard?> Function()? onScanCard;

  /// Shows "Save receipt" on the success screen when provided.
  final Future<void> Function(PaymentReceipt receipt)? onSaveReceipt;

  /// Shows the "Save this card with Onepay" toggle.
  final bool allowCardSaving;
}

enum OnepayThemeMode { system, light, dark }

/// Result of a host-provided card scanner.
@immutable
class ScannedCard {
  const ScannedCard({required this.number, this.expiry});
  final String number;

  /// `MM/YY` or `MMYY`.
  final String? expiry;
}
