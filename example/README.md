# onepay_ipg example

A demo merchant app for the
[onepay_ipg](https://pub.dev/packages/onepay_ipg) plugin. It shows the full
payment sheet for Onepay Internet Payment Gateway Sri Lanka: payment methods,
card entry, 3-D Secure, wallets, and the success and failure screens.

By default the app uses a fake client, so it runs without credentials or a
network connection and no money is charged.

## Requirements

- Flutter 3.3 or later (Dart 3.7)
- An Android device or emulator (API 23+) or an iOS device or simulator
  (iOS 12+)

## Run

From this folder:

```bash
flutter pub get
```

```bash
flutter run
```

Tap **Pay** to open the payment sheet.

## Try it out

Switches on the demo screen change how the fake payment behaves:

| Switch | What it does |
| --- | --- |
| **Dark mode** | Shows the sheet in the dark theme |
| **Payment succeeds** | Turn off to see a bank decline |
| **Card discounts** | Shows sample bank offers on the card option |

## Run against the Onepay sandbox

The example's identifiers must be registered with Onepay for your sandbox app
first: Android `lk.onepay.onepay_ipg` and iOS `lk.onepay.onepayIpgExample`
(see "Register your app" in the [plugin README](../README.md)). If you change
them, register the new ones.

To make real sandbox calls instead of using the fake client, pass the sandbox
credentials Onepay gave you when you start the app. The app never holds your
hash salt: it gets two hashes that your server makes from it. Onepay shares
the guide for creating them once you register your app.

> **Demo only:** a real app gets a new checkout hash from your server for every
> checkout. The demo passes a fixed `ONEPAY_CHECKOUT_HASH` for convenience,
> which works only because its payment is always LKR 100.00.

Start the app with your values:

```bash
flutter run --dart-define=ONEPAY_APP_ID=... --dart-define=ONEPAY_APP_TOKEN=... --dart-define=ONEPAY_CHECKOUT_HASH=... --dart-define=ONEPAY_IDENTITY_HASH=...
```

The identity hash is made for one package name / bundle id and platform, so
make one for the platform you run on.

Or keep them in a `env.json` file in this folder:

```json
{
  "ONEPAY_ENV": "sandbox",
  "ONEPAY_APP_ID": "<your app id>",
  "ONEPAY_APP_TOKEN": "<your app token>",
  "ONEPAY_CHECKOUT_HASH": "<checkout hash of LKR 100.00>",
  "ONEPAY_IDENTITY_HASH": "<identity hash of this platform's identifier>"
}
```

and run:

```bash
flutter run --dart-define-from-file=env.json
```

Then turn on **Use Onepay sandbox** in the app and tap **Pay**.

## Learn more

See the [plugin README](../README.md) for installation and integration.
