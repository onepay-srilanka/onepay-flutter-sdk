# onepay_ipg

A ready-made payment sheet for Flutter apps using **Onepay Internet Payment
Gateway Sri Lanka**. One call opens a bottom sheet that takes the customer from
choosing a payment method to a receipt, on Android and iOS.

## Features

- **Cards**: built-in card form with brand detection, or the gateway's hosted
  card page, depending on what is enabled for your merchant account.
- **3-D Secure**: the bank's verification page opens inside the sheet.
- **Wallets**: FriMi and Qplus, approved in the customer's wallet app.
- **Card discounts**: eligible bank offers are shown and applied automatically.
- **Verified results**: the outcome is always confirmed with Onepay, never
  taken from a page redirect.
- **Light and dark mode**, customisable colours and a bundled font.
- **Offline testing** with a fake client for demos and widget tests.

## Requirements

| Platform | Minimum |
| --- | --- |
| Flutter | 3.3 (Dart 3.7) |
| Android | API 23 |
| iOS | 12.0 |

You also need a merchant **app id**, **app token** and **hash salt** from
Onepay.

## Installation

```yaml
dependencies:
  onepay_ipg: ^1.0.0
```

No extra platform setup is needed. The plugin declares the `INTERNET`
permission on Android.

## Quick start

```dart
import 'package:onepay_ipg/onepay_ipg.dart';

final result = await OnepayIpg.pay(
  context,
  request: const PaymentRequest(
    merchantName: 'My Store',
    orderId: 'ORDER-0000123',
    amountMinor: 202010, // LKR 2,020.10
    customer: CustomerInfo(
      firstName: 'John',
      lastName: 'Doe',
      phone: '+94771234567',
      email: 'john@example.com',
    ),
  ),
  config: OnepayConfig(
    environment: OnepayEnvironment.sandbox, // .production for live payments
    appId: const String.fromEnvironment('ONEPAY_APP_ID'),
    appToken: const String.fromEnvironment('ONEPAY_APP_TOKEN'),
    hashSalt: const String.fromEnvironment('ONEPAY_HASH_SALT'),
  ),
);

switch (result) {
  case PaymentSuccess(:final reference, :final receipt):
    // Paid. Confirm the order on your backend.
  case PaymentFailure(:final code, :final message):
    // Declined, failed or not confirmed.
  case PaymentCancelled():
    // The customer closed the sheet before paying.
}
```

`OnepayIpg.pay` completes when the customer closes the sheet.

> **Keep your credentials out of source control.** Pass them at build time
> (for example with `--dart-define-from-file`) and always confirm payments on
> your own backend before fulfilling an order.

## Payment request

### Amounts

`amountMinor` is an integer in the currency's minor unit (the amount × 100):

| Amount | `amountMinor` |
| --- | --- |
| LKR 2,020.10 | `202010` |
| LKR 2,020.00 | `202000` |
| LKR 100.50 | `10050` |

If your price is a `double`, use `PaymentRequest.fromDouble`, which converts
and rounds safely:

```dart
PaymentRequest.fromDouble(
  merchantName: 'My Store',
  orderId: 'ORDER-0000123',
  amount: 2020.10, // amountMinor 202010
  customer: customer,
)
```

Two-decimal currencies such as LKR are supported.

### Validation rules

| Field | Rule |
| --- | --- |
| `currency` | `LKR`, `USD`, `AUD`, `JPY`, `EUR`, `GBP`, `SGD`, `INR`, `CAD` or `CHF` |
| `amountMinor` | LKR 100.00 minimum (1.00 for other currencies), 99,999,999.99 maximum |
| `orderId` | 10 to 21 characters |
| `customer` | first name, last name and phone required; valid email |

Invalid requests fail an `assert` in debug builds and are rejected again before
any network call in release builds; the customer sees a "contact the merchant"
message and `pay` returns `PaymentCancelled`. Call `request.validate()` to get
the list of problems yourself, for example in a test.

## Payment result

| Result | Meaning | Useful fields |
| --- | --- | --- |
| `PaymentSuccess` | Payment confirmed by Onepay | `reference`, `receipt` |
| `PaymentFailure` | Declined, failed or not confirmed | `code`, `title`, `message` |
| `PaymentCancelled` | Closed before paying | — |

- `reference` is Onepay's payment reference (also in `receipt.reference`).
- `receipt.amountMinor` is the amount paid; `receipt.discountMinor` is the
  discount applied (0 if none).
- `PaymentFailure.code` is a stable category such as `rejected_by_bank`. Branch
  on the result type and `code`, not on message text.
- `code == 'unconfirmed'` means Onepay had not confirmed the payment in time
  (for example a wallet request still open). **Check your backend before
  asking the customer to pay again.**

## Configuration

All options are on `OnepayConfig`:

| Option | Default | Description |
| --- | --- | --- |
| `environment` | `sandbox` | `OnepayEnvironment.sandbox` or `.production` |
| `appId`, `appToken`, `hashSalt` | — | Merchant credentials from Onepay |
| `themeMode` | `system` | Light, dark or follow the app |
| `tokens` | built-in | `OnepayTokens` to override colours |
| `walletApprovalTimeout` | 2 minutes | Time the customer has to approve in the wallet app |
| `successAutoCloseDelay` | 4 seconds | Closes the success screen; `null` keeps it open |
| `failureAutoCloseDelay` | 6 seconds | Closes the failure screen; `null` keeps it open |
| `debugLogs` | debug builds | Logs requests and responses with secrets redacted |
| `client` | HTTP client | Replace the backend, e.g. with `FakeOnepayClient` |

## Payment methods

The sheet only shows the methods Onepay has enabled for your merchant account:

- **Debit or credit card**: Visa, Mastercard and other supported cards. Card
  details are encrypted on the device; the plain card number never leaves the
  app or appears in logs.
- **FriMi and Qplus**: the customer enters their registered mobile number and
  approves the payment in the wallet app.
- **Card discounts**: when the merchant is eligible, bank offers appear on the
  card option. The full-price card payment is always available, and totals
  always come from Onepay.

## Testing

Use `OnepayEnvironment.sandbox` with your sandbox credentials while
integrating. To run the whole flow without a network connection, for demos or
widget tests, use the fake client:

```dart
OnepayConfig(client: FakeOnepayClient());
OnepayConfig(client: FakeOnepayClient(cardDiscounts: true)); // with offers
```

## Limitations

- FriMi and Qplus are available in production only.
- Google Pay (Android) is planned and disabled in this release.
- Apple Pay is not supported.

## Example

A runnable demo app is in [`example/`](example/).

## Support

For merchant accounts, credentials and payment queries, contact Onepay.

## License

Released under the [MIT License](LICENSE). The bundled Hanken Grotesk font is
licensed under the [SIL Open Font License 1.1](assets/fonts/OFL.txt).
