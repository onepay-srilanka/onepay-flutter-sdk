import 'onepay_api_exception.dart';

/// Which Onepay backend the SDK talks to.
enum OnepayEnvironment {
  /// UAT backend. Safe for testing; no real money moves.
  sandbox(
    checkoutBaseUrl: 'https://onepay-api-manager-uat.onepayapi.lk/v3',
    merchantBaseUrl: 'https://onepay-merchant-uat-v3.onepayapi.lk/v3/gateway',
    cardProviderBaseUrl: 'https://onepay-bancstac-uat.onepayapi.lk/api',
    mpgsBaseUrl: 'https://onepay-mpgs-uat.onepayapi.lk/api/v3',
    cardEncryptionPublicKey: _publicKey,
    // FriMi has no UAT service.
    frimiBaseUrl: _unset,
    qplusBaseUrl: _qplus,
  ),

  /// Live backend. Payments move real money.
  production(
    checkoutBaseUrl: 'https://api.onepay.lk/v3',
    merchantBaseUrl: 'https://onepay-merchant.onepayapi.lk/v3/gateway',
    cardProviderBaseUrl: 'https://onepay-bancstac-live.onepayapi.lk/api',
    mpgsBaseUrl: 'https://onepay-mpgs-live.onepayapi.lk/api/v3',
    cardEncryptionPublicKey: _publicKey,
    frimiBaseUrl: 'https://onepay-frimi-live.onepayapi.lk/api/transaction',
    qplusBaseUrl: _qplus,
  );

  const OnepayEnvironment({
    required this.checkoutBaseUrl,
    required this.merchantBaseUrl,
    required this.cardProviderBaseUrl,
    required this.mpgsBaseUrl,
    required this.cardEncryptionPublicKey,
    required this.frimiBaseUrl,
    required this.qplusBaseUrl,
  });

  static const String _unset = '';

  /// Qplus has one address for every environment.
  static const String _qplus = 'https://payment-qplus.onepay.lk/qplus/1.0';

  /// Public key (not a secret) for card details and FriMi phone numbers, the
  /// same in both environments.
  static const String _publicKey = '''
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAuU5jIuZ00tSfszJR6H4i
fAelmPJoHa+ybYQ5WkdyGh7Xy9ulX8rjgtUIn/hU8/s5CID3zhoPYnqx9CqQKpaK
fgljAYdWNFBYHdnzAzOFQUTknd6BMFZLZ1DkY+pcYtn6iT9vXpn7SeoSanACZOip
bYvMykCfliS3AdEly9aeWtJvA7pI01sPA0L4eknaSQ5zBCeDidDbuXCwXPMQEAde
oRmMqAVGmUX4EuW8y3RuZbHPcvN5VnKdOOiTQa7TFI9kZMYL1qrH1ttwCyd3qTAM
E0W6/gMusliKrZbl4BL3ug3VKo7ygnMaxSyoEYxZnx6j05pWaPhFuMY7fgcSqGiT
gwIDAQAB
-----END PUBLIC KEY-----''';

  // Each base URL holds everything its endpoints share, so the paths in
  // OnepayHttpClient start after it.

  /// Base of the checkout link and transaction status APIs:
  /// `https://<host>/v3`.
  final String checkoutBaseUrl;

  /// Base of the gateway verify and card discount APIs:
  /// `https://<host>/v3/gateway`.
  final String merchantBaseUrl;

  /// Base of the hosted card page service (PAYCORP / Bancstac):
  /// `https://<host>/api`.
  final String cardProviderBaseUrl;

  /// Base of the MPGS (Visa / Mastercard / Amex) card service:
  /// `https://<host>/api/v3`.
  final String mpgsBaseUrl;

  /// RSA public key (PEM) card details and FriMi phone numbers are encrypted
  /// with.
  final String cardEncryptionPublicKey;

  /// Base of the FriMi wallet service, or empty where it does not exist:
  /// `https://<host>/api/transaction`.
  final String frimiBaseUrl;

  /// Base of the Qplus wallet service: `https://<host>/qplus/1.0`.
  final String qplusBaseUrl;

  /// Resolves [path] under [checkoutBaseUrl].
  Uri checkoutUri(String path, [Map<String, String>? query]) =>
      _resolve(checkoutBaseUrl, path, query);

  /// Resolves [path] under [merchantBaseUrl].
  Uri merchantUri(String path, [Map<String, String>? query]) =>
      _resolve(merchantBaseUrl, path, query);

  /// Resolves [path] under [cardProviderBaseUrl].
  Uri cardProviderUri(String path, [Map<String, String>? query]) =>
      _resolve(cardProviderBaseUrl, path, query);

  /// Resolves [path] under [mpgsBaseUrl].
  Uri mpgsUri(String path, [Map<String, String>? query]) =>
      _resolve(mpgsBaseUrl, path, query);

  /// Resolves [path] under [frimiBaseUrl].
  Uri frimiUri(String path) => _resolve(frimiBaseUrl, path, null);

  /// Resolves [path] under [qplusBaseUrl].
  Uri qplusUri(String path) => _resolve(qplusBaseUrl, path, null);

  Uri _resolve(String base, String path, Map<String, String>? query) {
    if (base.isEmpty) {
      throw OnepayApiException(
        OnepayApiErrorKind.configuration,
        'The $name environment is not configured yet.',
      );
    }
    final uri = Uri.parse('$base$path');
    return query == null ? uri : uri.replace(queryParameters: query);
  }
}
