# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
