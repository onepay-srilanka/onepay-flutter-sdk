import 'onepay_api_exception.dart';

/// Which Onepay backend the SDK talks to.
enum OnepayEnvironment {
  /// UAT backend. Safe for testing; no real money moves.
  sandbox(
    checkoutBaseUrl: 'https://onepay-api-manager-uat.onepayapi.lk/v3',
    merchantBaseUrl: 'https://onepay-merchant-uat-v3.onepayapi.lk/v3/gateway',
    sdkBaseUrl:
        'https://plugin-be-uat-hyf8d9evcebpfzfp.southeastasia-01.azurewebsites.net/api/v1/sdk',
    cardEncryptionPublicKey: _publicKey,
    // FriMi has no UAT service.
    frimiAvailable: false,
  ),

  /// Live backend. Payments move real money.
  production(
    checkoutBaseUrl: 'https://api.onepay.lk/v3',
    merchantBaseUrl: 'https://onepay-merchant.onepayapi.lk/v3/gateway',
    sdkBaseUrl: 'https://plugin-be-v2.onepay.lk/api/v1/sdk',
    cardEncryptionPublicKey: _publicKey,
    frimiAvailable: true,
  );

  const OnepayEnvironment({
    required this.checkoutBaseUrl,
    required this.merchantBaseUrl,
    required this.sdkBaseUrl,
    required this.cardEncryptionPublicKey,
    required this.frimiAvailable,
  });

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

  /// Base of the transaction status API: `https://<host>/v3`.
  final String checkoutBaseUrl;

  /// Base of the SDK verify and card discount APIs:
  /// `https://<host>/v3/gateway`.
  final String merchantBaseUrl;

  /// Base of the Onepay SDK service (plugin-be), which takes the session's
  /// client secret and starts card, Google Pay and wallet payments:
  /// `https://<host>/api/v1/sdk`.
  final String sdkBaseUrl;

  /// RSA public key (PEM) card details and FriMi phone numbers are encrypted
  /// with.
  final String cardEncryptionPublicKey;

  /// Whether FriMi payments exist in this environment (there is no FriMi
  /// UAT service).
  final bool frimiAvailable;

  /// Resolves [path] under [checkoutBaseUrl].
  Uri checkoutUri(String path, [Map<String, String>? query]) =>
      _resolve(checkoutBaseUrl, path, query);

  /// Resolves [path] under [merchantBaseUrl].
  Uri merchantUri(String path, [Map<String, String>? query]) =>
      _resolve(merchantBaseUrl, path, query);

  /// Resolves [path] under [sdkBaseUrl].
  Uri sdkUri(String path) => _resolve(sdkBaseUrl, path, null);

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
