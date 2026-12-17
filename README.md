# onepay_ipg

A ready-made payment sheet for Flutter apps using **Onepay Internet Payment
Gateway Sri Lanka**. One call opens a bottom sheet that takes the customer from
choosing a payment method to a receipt, on Android and iOS.

## Features

- **Cards**: built-in card form with brand detection, or the gateway's hosted
  card page, depending on what is enabled for your merchant account. With both
  the hosted page and American Express enabled, each has its own row.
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
Onepay, and your app's identifiers registered with Onepay (see
[Register your app](#register-your-app)). The hash salt stays on **your
server**: it makes two hashes that the app sends (see
[Create the hashes on your server](#create-the-hashes-on-your-server)).

## Installation

```yaml
dependencies:
  onepay_ipg: ^1.1.2
```

No extra platform setup is needed. The plugin declares the `INTERNET`
permission on Android.

## Register your app

Onepay only creates payments for apps it knows. Before your first payment,
email Onepay your merchant **app id** and your app's identifiers, for each
environment you use (sandbox and live):

| Platform | Identifier | Where to find it |
| --- | --- | --- |
| Android | Package name (`applicationId`) | `android/app/build.gradle(.kts)` → `defaultConfig.applicationId` |
| iOS | Bundle identifier | Xcode → Runner target → General → Bundle Identifier |

The plugin never sends the identifier itself. Your server makes an
**identity hash** from it (see below), and the app sends that. Every variant
you ship or test needs its own entry and its own identity hash: build flavours
and suffixes such as `.debug` or `.staging` are different identifiers. An app
whose identity hash matches no registered identifier gets a `PaymentFailure`
and, in debug logs, `Onepay did not accept this app's identity`.

## Create the hashes on your server

The plugin takes two hashes that **you create with your hash salt, on your
own server**. The salt never goes into the app, so nobody who unpacks your app
can sign payments or forge your identity.

## Quick start

```dart
import 'package:onepay_ipg/onepay_ipg.dart';

final result = await OnepayIpg.pay(
  context,
  request: PaymentRequest(
    merchantName: 'My Store',
    orderId: 'ORDER-0000123',
    amountMinor: 202010, // LKR 2,020.10
    customer: CustomerInfo(
      firstName: 'John',
      lastName: 'Doe',
      phone: '+94771234567',
      email: 'john@example.com',
    ),
    // Ask your server for it on every payment, with the amount.
    checkoutHash: checkoutHashFromYourServer,
  ),
  config: OnepayConfig(
    environment: OnepayEnvironment.sandbox, // .production for live payments
    appId: const String.fromEnvironment('ONEPAY_APP_ID'),
    appToken: const String.fromEnvironment('ONEPAY_APP_TOKEN'),
    // Made on your server, see "Create the hashes on your server".
    identityHash: const String.fromEnvironment('ONEPAY_IDENTITY_HASH'),
  ),
);

switch (result) {
  case PaymentSuccess(:final reference, :final receipt):
    // Paid. Confirm the order on your backend.
  case PaymentFailure(:final code, :final message):
    // Declined, failed, not confirmed or the session ended.
  case PaymentCancelled():
    // The customer closed the sheet before paying.
}
```

`OnepayIpg.pay` completes when the customer closes the sheet.

> **Keep your credentials out of source control.** Pass them at build time
> (for example with `--dart-define-from-file`). Never put the hash salt in the
> app. Anything built into an app can be extracted from it, and the registered
> app identifier is not a secret either, so **always confirm the payment and its amount on your own backend**
> (with Onepay's transaction status API) before fulfilling an order. Never
> trust the result the app reports.

## Payment session

Each payment runs in a session that starts when the sheet creates the
payment. Payment calls use a short-lived secret that works only for that one
payment, and only from the app it was created for.

- A session lasts **30 minutes**.
- During its **last minute** the sheet shows "Your payment session ends in
  0:59", counting down.
- When it ends, the sheet **closes by itself** with a `PaymentFailure` whose
  `code` is `session_expired`. Start a new payment to try again.
- A payment already under way (bank verification, a wallet approval, a charge
  being confirmed) is never cut off: the sheet shows how it ended, and closes
  once the customer would start another payment.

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
| `checkoutHash` | Required with Onepay. 64 hex characters, made on your server |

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
- `code == 'session_expired'` means the payment session ended before the
  customer paid (see [Payment session](#payment-session)). If the customer had
  already tried to pay, check your backend before asking them to pay again.

## Configuration

All options are on `OnepayConfig`:

| Option | Default | Description |
| --- | --- | --- |
| `environment` | `sandbox` | `OnepayEnvironment.sandbox` or `.production` |
| `appId` | — | Merchant app id issued by Onepay |
| `appToken` | — | Merchant app token issued by Onepay |
| `identityHash` | — | Identity hash of this app, made on your server (see [above](#create-the-hashes-on-your-server)) |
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
integrating; your app identifiers must be registered for the sandbox too. To
run the whole flow without a network connection, for demos or widget tests,
use the fake client:

```dart
OnepayConfig(client: FakeOnepayClient());
OnepayConfig(client: FakeOnepayClient(cardDiscounts: true)); // with offers
// A short session, to see the warning and the automatic close.
OnepayConfig(client: FakeOnepayClient(sessionLifetime: Duration(minutes: 2)));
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
