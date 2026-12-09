/// Why a Onepay API call failed.
enum OnepayApiErrorKind {
  /// No connection or the host could not be reached.
  network,

  /// The server did not answer in time.
  timeout,

  /// Credentials were rejected (HTTP 401/403).
  unauthorized,

  /// The server failed (HTTP 5xx) or returned an error status.
  server,

  /// The response was not in the expected shape.
  invalid,

  /// The SDK is not configured for what was asked (missing credentials,
  /// environment without hosts), or Onepay rejected the request as invalid
  /// (HTTP 400). Retrying cannot fix it.
  configuration,
}

/// Thrown by the HTTP client for transport and protocol failures. Business
/// outcomes (declines) are never thrown; see `OnepayClient`.
class OnepayApiException implements Exception {
  const OnepayApiException(
    this.kind,
    this.message, {
    this.httpStatus,
    this.backendStatus,
    this.backendMessage,
  });

  final OnepayApiErrorKind kind;

  /// HTTP status of the response, when the server answered at all.
  final int? httpStatus;

  /// `status` field of the error body (e.g. 1003), when there was one.
  final int? backendStatus;

  /// `message` field of the error body (e.g. `card_payment_initiate_failed`).
  final String? backendMessage;

  /// Developer-facing detail. Never contains credentials.
  final String message;

  /// Short sentence safe to show the customer.
  String get userMessage => switch (kind) {
    OnepayApiErrorKind.network =>
      'Check your internet connection and try again.',
    OnepayApiErrorKind.timeout =>
      'The payment service is taking too long to respond.',
    OnepayApiErrorKind.unauthorized || OnepayApiErrorKind.configuration =>
      'This payment cannot be started right now. Please contact the '
          'merchant.',
    OnepayApiErrorKind.server || OnepayApiErrorKind.invalid =>
      'The payment service is unavailable. Please try again shortly.',
  };

  @override
  String toString() => 'OnepayApiException(${kind.name}: $message)';
}
