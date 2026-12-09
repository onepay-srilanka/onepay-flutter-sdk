# onepay_ipg: development guide

Internal notes for people working on this package. The public guide published
to pub.dev is [README.md](README.md); keep usage docs there and architecture,
backend contracts and release steps here.

> This file contains internal endpoints and backend behaviour. It is excluded
> from the published package by [`.pubignore`](.pubignore). Keep it that way.

## Setup

```bash
flutter pub get
dart run pigeon --input pigeons/onepay_ipg.dart   # regenerate native bindings
flutter analyze
flutter test
```

Run the demo (fake client, no credentials needed):

```bash
cd example && flutter run
```

Run the demo against the Onepay sandbox:

```bash
cd example && flutter run --dart-define=ONEPAY_APP_ID=... \
  --dart-define=ONEPAY_APP_TOKEN=... --dart-define=ONEPAY_HASH_SALT=...
```

Live Google Pay testing is described under [Google Pay](#testing-google-pay-live-android).

## Layout

| Path | Purpose |
| --- | --- |
| `lib/onepay_ipg.dart` | Public API (barrel). Anything not exported here is private. |
| `lib/src/api` | `OnepayClient` contract, `OnepayHttpClient`, `FakeOnepayClient`, models, encryption, environments |
| `lib/src/controller` | `PaymentController`: the journey state machine |
| `lib/src/ui` | Sheet shell, screens and widgets |
| `lib/src/theme` | `OnepayTokens` (`ThemeExtension`, light/dark) and `OnepayMotion` |
| `lib/src/features.dart` | Release feature flags (`OnepayFeatures`) |
| `pigeons/` | Pigeon schema for the native bridge |
| `android/`, `ios/` | Google Pay (Android); Apple Pay is a stub on iOS |
| `example/` | Demo app |

## Backend

### Environments

Sandbox targets Onepay UAT, production the live hosts. Each base URL in
`OnepayEnvironment` already includes the path its endpoints share. Don't repeat
it in `OnepayHttpClient` paths, and keep it when changing a host.

| Base URL | Ends with | Endpoints |
| --- | --- | --- |
| `checkoutBaseUrl` | `/v3` | `/checkout/link/`, `/transaction/status/` |
| `merchantBaseUrl` | `/v3/gateway` | `/sdk/verify/`, `/transaction/discount/{banks,apply,reset}/` |
| `cardProviderBaseUrl` | `/api` | `/redirect/` (PAYCORP hosted page) |
| `mpgsBaseUrl` | `/api/v3` | `/mpgs/redirect/`, `/mpgs/google-pay/` |

### Checkout and verify

1. **Create checkout**: `POST /v3/checkout/link/`. `orderId` is sent as
   `reference`. The `hash` field is SHA-256 of
   `app_id + currency + str(amount) + hashSalt`. `PaymentRequest.validate()`
   runs first, so an invalid request never reaches the network. HTTP 400 (or a
   body `status` of 400) maps to `OnepayApiErrorKind.configuration`.
2. **Verify**: `POST /v3/gateway/sdk/verify/` with the app id and token, while
   the sheet shows a skeleton. The response is stored raw on
   `PaymentController.paymentOptions`. It is served by `SdkVerifyView` in
   `onepay_merchant_new`, which only answers for the app's own transactions,
   leaves out merchant secrets and is rate limited per IP and per app (429,
   shown as "try again shortly").

`/verify/{txId}/` with its shared `X-API-Key` is for Onepay's own web gateway.
**Never ship that key in this package.**

### Payment methods

`provider_keys` from verify are matched in `lib/src/api/payment_methods.dart`:

| Provider key | Shown as |
| --- | --- |
| `MASTERCARD`, `NTB-AMEX` | "Debit or credit card" with the sheet's own card form |
| `PAYCORP` | "Debit or credit card", hosted card page in a web view |
| `FRIMI`, `HELAPAY`, `Q-PLUS` | Wallet tiles |
| `GPAY-*` | Google Pay (ignored while the feature flag is off) |

Other keys (for example `KOKOPAY`) are ignored. To add a provider, add its key
to the lists in `payment_methods.dart` or give a `WalletProvider` a
`providerKey`.

### Own card form (MASTERCARD / NTB-AMEX)

- Card details are encrypted on the device with RSA-OAEP SHA-1 (what the Go
  service `mpgs-go` decrypts), base64 encoded, and posted to
  `/api/v3/mpgs/redirect/` with `provider_id` (the `provider_keys` id of the
  gateway). The name on the card is required.
- Visa and Mastercard go to `MASTERCARD`; every other card goes to `NTB-AMEX`.
  A card whose gateway the merchant doesn't have is refused before sending.
- A non-1000 `status` is a failure even with HTTP 200.

| Card service sends | Sheet does |
| --- | --- |
| `data.acs_url` + `data.acs_creq` | Opens the bank's 3-D Secure page (posts `creq` to the ACS) |
| `data.redirect_url`, or empty `data` | Keeps loading and fetches the transaction result |
| Any other `data` | "Card declined" |
| HTTP error with `card_payment_initiate_failed` | "Check your card details" |
| `status` 1002 (no card gateway) | "Card payments unavailable" with **Try another payment option** |
| Any other HTTP error | "Payment service unavailable" with **Try again** |

Errors before the card service answers (offline, timeout, service or setup
error) show the short failure card under the amount, and always say no money
was taken.

### Hosted card page (PAYCORP)

`POST {"onepay_transaction_id": ...}` to `/api/redirect/` on the Bancstac host
of the environment and load the returned `paymentPageUrl` (https only). The
service gives up after 60 s, so the client waits 65 s. After 8 s the sheet
shows a "slow" hint with **Cancel**. HTTP 408 and 504 map to
`OnepayApiErrorKind.timeout`. PAYCORP checkouts have no discounts.

### Transaction result

The outcome always comes from `POST /v3/transaction/status/` (app token), never
from the redirect.

| `status` | `transaction_status` | Outcome |
| --- | --- | --- |
| `true` | any | Paid |
| `false` | contains `FAILED`, or `FRIMI_TIMED_OUT` | Declined |
| `false` | `PENDING`, empty or anything else | Keep polling |

- While the hosted or 3-D Secure page is open: every 3 s.
- After the redirect, or a card accepted without 3-D Secure: at 2 s, then every
  5 s, up to 60 s. Still pending then becomes `Unconfirmed`
  (`PaymentFailure.code == 'unconfirmed'`) with only **Close**.
- A few consecutive failed checks are tolerated before giving up.

### Wallets

The phone number is always sent with a leading 0. The customer has
`walletApprovalTimeout` (2 minutes) to approve.

| Wallet | Number sent | Final `transaction_status` |
| --- | --- | --- |
| FriMi | RSA encrypted | `FRIMI_SUCCESS`, `FRIMI_FAILED`, `FRIMI_TIMED_OUT` |
| Qplus | Plain | `Q_PLUS_SUCCESS`, `Q_PLUS_FAILED` (`Q_PLUS_TRANSACTION_INITIATED` is pending) |

Once a request is sent, only a failure written by the same wallet ends the
payment. FriMi has no UAT service, so it only works in production. The HelaPay
charge call is not wired up in `OnepayHttpClient` yet.

### Card discounts

Shown when verify returns `is_eligible_for_discount: true`. A transaction holds
one discount: it is reset before another is applied and before returning to the
methods list, so wallets and Google Pay always charge the full amount. If an
apply or reset call gets no clear answer, **Pay** stays disabled until a reset
confirms the total. Card numbers are checked against the offer's ranges from
the 6th digit.

### Google Pay

Switched off for release by `OnepayFeatures.googlePay` in
`lib/src/features.dart` while Google's production approval is pending. Set it
to `true` to release; tests that cover Google Pay turn it on in `setUpAll`.

- Verify's `google_pay` (built by `onepay_merchant_new` from the app's `GPAY-*`
  provider and its `mid`) becomes `GooglePaySetup`.
- The merchant's Google merchant id comes from `OnepayConfig.googlePayMerchantId`.
  Live checkouts without it hide Google Pay. Sandbox uses Google's TEST
  environment.
- `GooglePayRequests` builds the request like the web gateway (Visa and
  Mastercard, `assuranceDetailsRequired`). `chargeGooglePay` posts the token to
  `/api/v3/mpgs/google-pay/` with `provider_id` as a string. A `3ds_pending`
  answer reuses the card 3-D Secure flow.
- A charge that gets no answer is never offered again; the sheet waits for the
  result instead.

#### Testing Google Pay live (Android)

**Real money is charged** (LKR 100.00 per payment with the example app).

Set `OnepayFeatures.googlePay` to `true` first, and don't release that change.

You need:

- A **live** Onepay app (id, token, hash salt) with a `GPAY-LKR` provider.
- Google's production approval for the example app in the merchant's
  [Google Pay & Wallet Console](https://pay.google.com/business/console). The
  console lists apps published on Google Play under the same Google account.
- That console's Google merchant id (`BCR2DN…`).

Steps, from `example/`:

1. Create the release key (once): `android/create_release_key.sh`. It asks for
   a password, writes `~/keystores/onepay_ipg_example.jks` and
   `android/key.properties`, and prints the key's fingerprints. Back up the
   keystore and password; never commit either file.
2. Create `live.json` (git-ignored) with `ONEPAY_ENV` (`production`),
   `ONEPAY_APP_ID`, `ONEPAY_APP_TOKEN`, `ONEPAY_HASH_SALT` and
   `GOOGLE_PAY_MERCHANT_ID`. The values are compiled into the app, so share the
   build only with trusted testers and never on a public track.
3. Build for Google Play with
   `flutter build appbundle --release --dart-define-from-file=live.json`, or
   install on a phone with
   `flutter run --release --dart-define-from-file=live.json`.
4. In the app, turn on **Use Onepay LIVE**, then pay.

With Play App Signing, the build installed from Play is signed with Google's
key, not yours. Its fingerprints are in Play Console under App integrity.

## Assets

- Hanken Grotesk (SIL Open Font License, `assets/fonts/OFL.txt`) is bundled as
  a single variable font. Text styles come from `OnepayTokens` and set the
  `wght` axis explicitly.
- Wallet logos, the Google Pay icon and card network marks are under
  `assets/images/`. Replace a file to rebrand; add a wallet with
  `WalletProvider.logoAsset` and `logoPackage`.

## Releasing

1. Update `version` in `pubspec.yaml` ([Semantic Versioning](https://semver.org)).
2. Add a section to `CHANGELOG.md` (Keep a Changelog format; short, user
   facing, no internal endpoints or backend names).
3. Update the dependency line in `README.md` if the major or minor version
   changed.
4. Check that `OnepayFeatures` flags are set for release.
5. Run `flutter analyze` and `flutter test`.
6. Run `dart pub publish --dry-run` and check the file list: no
   `DEVELOPMENT.md`, credentials, `live.json` or keystores.
7. Tag the release (`v1.0.0`) and publish with `dart pub publish`.
