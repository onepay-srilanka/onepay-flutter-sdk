# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 1.2.0 - 2026-12-17

### Changed

- The card options show card network logos instead of a list of names, and
  Diners is now called "Diners Club".
- Production payments now use Onepay's new service address. Update to this
  version to keep taking card and wallet payments.

### Fixed

- Merchants with both the hosted card page and American Express now get two
  card options. Before, only the built-in form was shown, and Visa and
  Mastercard payments failed with "Card not accepted".

## 1.1.2 - 2026-12-15

### Changed

- Package contents only; no changes to how the plugin works.

## 1.1.1 - 2026-12-15

### Changed

- Updated how Onepay accepts the hash key: the checkout hash must now be
  created with your hash salt as a key. Hashes made the previous way are no
  longer accepted, so update the code on your server.

## 1.1.0 - 2026-12-15

Payments are now tied to your registered app and run in a short-lived
payment session.

### Breaking

- **Register your app with Onepay before upgrading.** Email Onepay your
  Android package name and iOS bundle id for each environment. Onepay refuses
  payments from apps it does not know (`PaymentFailure`).
- **Your server now makes two hashes; `OnepayConfig.hashSalt` is gone.** The
  hash salt no longer goes into the app. Pass a checkout hash for every payment
  in `PaymentRequest.checkoutHash` and an identity hash per platform and
  flavour in `OnepayConfig.identityHash`.
- `OnepayClient.createTransaction` is renamed `startTransaction`. Custom
  `OnepayClient` implementations must rename it.

### Added

- Payment session: payment calls use a short-lived secret that only works for
  that one payment and from the app it was created for. The session lasts 30
  minutes; the sheet warns during its last minute and then closes by itself
  with `PaymentFailure.code == 'session_expired'`. A payment already under way
  is never cut off.
- `CheckoutTransaction` carries the session's `clientSecret`, `identityHash`
  and `sessionLifetime`.
- `FakeOnepayClient(sessionLifetime: ...)` to try the session warning.
- `PaymentRequest.checkoutHash`, `PaymentRequest.validateHash()` and
  `OnepayConfig.identityHash` (see Breaking).

## 1.0.0 - 2026-12-08

Initial release.

### Added

- `OnepayIpg.pay`: a payment sheet from payment method to receipt, for
  Android and iOS.
- Card payments with a built-in card form (brand detection, on-device
  encryption) or the gateway's hosted card page.
- 3-D Secure verification inside the sheet.
- FriMi and Qplus wallet payments.
- Card discounts for eligible merchants.
- Payment results verified with Onepay: `PaymentSuccess`, `PaymentFailure`
  (with `code`) and `PaymentCancelled`.
- `PaymentRequest.validate()` and `PaymentRequest.fromDouble`.
- Sandbox and production environments.
- Light and dark themes, customisable with `OnepayTokens`.
- `FakeOnepayClient` for offline demos and tests.

### Known limitations

- Google Pay (Android) is included but disabled until production approval.
- Apple Pay is not supported.
- FriMi and Qplus are available in production only.
