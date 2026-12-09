import 'models.dart';
import 'onepay_client.dart';
import 'onepay_api_exception.dart';
import 'wallet_messages.dart';

/// Where a transaction stands, as far as Onepay's backend knows.
enum TransactionState {
  /// Money was taken.
  paid,

  /// Not final yet (or not a state this SDK knows): keep asking.
  pending,

  /// The payment failed or timed out. Final.
  failed,
}

/// Parsed `v3/transaction/status/` response.
///
/// The endpoint's boolean `status` is `false` for both pending and failed
/// payments, so the free-text `transaction_status` column decides between
/// them.
class TransactionStatus {
  const TransactionStatus({
    required this.state,
    required this.ipgTransactionId,
    this.amount,
    this.currency,
    this.paidOn,
    this.rawStatus,
  });

  final TransactionState state;
  final String ipgTransactionId;
  final num? amount;
  final String? currency;
  final DateTime? paidOn;

  /// `transaction_status` as sent; passed on to the host app.
  final String? rawStatus;

  /// Reads the body of a 200 response. Throws [OnepayApiException] when the
  /// body is not in the expected shape.
  factory TransactionStatus.fromResponse(Map<String, Object?> json) {
    final data = json['data'];
    if (data is! Map) {
      throw const OnepayApiException(
        OnepayApiErrorKind.invalid,
        'Transaction status response had no data.',
      );
    }
    final raw = data['transaction_status'];
    final text = raw is String ? raw : null;
    final id = data['ipg_transaction_id'];
    return TransactionStatus(
      state: classify(paid: data['status'] == true, transactionStatus: text),
      ipgTransactionId: id is String ? id : '',
      amount: data['amount'] is num ? data['amount'] as num : null,
      currency: data['currency'] is String ? data['currency'] as String : null,
      paidOn: _parseTime(data['paid_on']),
      rawStatus: text,
    );
  }

  /// `transaction_status` is free text ("PENDING", "CARD FAILED", ...), so
  /// the keywords are matched anywhere in it, ignoring case.
  /// `FRIMI_TIMED_OUT` also counts as failed. Anything unrecognised stays
  /// pending: the poll then ends as "unconfirmed" rather than guessing.
  static TransactionState classify({
    required bool paid,
    required String? transactionStatus,
  }) {
    if (paid) return TransactionState.paid;
    final s = (transactionStatus ?? '').toUpperCase();
    if (s.contains('FAILED') || s.contains('TIMED_OUT')) {
      return TransactionState.failed;
    }
    return TransactionState.pending;
  }

  /// The outcome of a payment with [wallet], or `null` while it is pending.
  ///
  /// Only a failure the wallet wrote itself ([statusPrefix], e.g.
  /// `FRIMI_FAILED`) counts. The column is shared by every payment method and
  /// FriMi leaves the previous text in place while the customer approves, so an
  /// earlier card failure must not end this payment.
  PaymentOutcome? toWalletOutcome({
    required PaymentRequest request,
    required String paidWith,
    required WalletProvider wallet,
    required String statusPrefix,
  }) {
    if (state != TransactionState.failed) {
      return toOutcome(request: request, paidWith: paidWith);
    }
    final s = (rawStatus ?? '').toUpperCase();
    if (!s.startsWith(statusPrefix)) return null;
    return s.contains('TIMED_OUT')
        ? WalletMessages.timedOut(wallet)
        : WalletMessages.failed(wallet);
  }

  /// `paid_on` is `null` until paid; the format is "2021-10-05 11:16:42".
  static DateTime? _parseTime(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value.replaceFirst(' ', 'T'));
  }

  /// The receipt for a paid transaction. The amount and currency are the
  /// server's; the order id is the merchant's own.
  PaymentReceipt toReceipt({
    required PaymentRequest request,
    required String paidWith,
    DateTime? now,
  }) => PaymentReceipt(
    reference: ipgTransactionId,
    paidAt: paidOn ?? now ?? DateTime.now(),
    paidWith: paidWith,
    orderId: request.orderId,
    amountMinor: amount == null ? request.amountMinor : (amount! * 100).round(),
    currency: currency ?? request.currency,
  );

  /// The outcome to show, or `null` while the payment is still pending.
  PaymentOutcome? toOutcome({
    required PaymentRequest request,
    required String paidWith,
  }) => switch (state) {
    TransactionState.paid => Paid(
      toReceipt(request: request, paidWith: paidWith),
    ),
    TransactionState.failed => Declined(
      title: 'Payment was not completed',
      message:
          'The payment did not go through. No money was taken, or it will be '
          'returned to you automatically. You can try again.',
      code: 'failed',
    ),
    TransactionState.pending => null,
  };
}
