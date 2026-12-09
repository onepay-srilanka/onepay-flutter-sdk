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

To make real sandbox calls instead of using the fake client, pass the sandbox
credentials Onepay gave you when you start the app:

```bash
flutter run --dart-define=ONEPAY_APP_ID=... --dart-define=ONEPAY_APP_TOKEN=... --dart-define=ONEPAY_HASH_SALT=...
```

Or keep them in a `live.json` file in this folder:

```json
{
  "ONEPAY_ENV": "sandbox",
  "ONEPAY_APP_ID": "<your app id>",
  "ONEPAY_APP_TOKEN": "<your app token>",
  "ONEPAY_HASH_SALT": "<your hash salt>"
}
```

and run:

```bash
flutter run --dart-define-from-file=live.json
```

Then turn on **Use Onepay sandbox** in the app and tap **Pay**.

`live.json` is git-ignored. Never commit credentials.

## Learn more

See the [plugin README](../README.md) for installation and integration.
