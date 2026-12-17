import 'package:flutter/services.dart';

/// Supported card networks. Detection follows the canvas rules.
enum CardBrand {
  visa('VISA'),
  mastercard('Mastercard'),
  amex('AMEX'),
  diners('Diners Club'),
  discover('Discover');

  const CardBrand(this.label);
  final String label;

  /// Detects the brand from the digits typed so far, or null when unknown.
  static CardBrand? detect(String input) {
    final n = digitsOnly(input);
    if (n.isEmpty) return null;
    if (n.startsWith('4')) return visa;
    if (RegExp(r'^5[1-5]').hasMatch(n) || RegExp(r'^2[2-7]').hasMatch(n)) {
      return mastercard;
    }
    if (RegExp(r'^3[47]').hasMatch(n)) return amex;
    if (RegExp(r'^3[068]').hasMatch(n)) return diners;
    if (n.startsWith('6')) return discover;
    return null;
  }
}

String digitsOnly(String v) => v.replaceAll(RegExp(r'\D'), '');

/// Luhn checksum.
bool passesLuhn(String number) {
  final d = digitsOnly(number);
  if (d.length < 12) return false;
  var sum = 0;
  var alt = false;
  for (var i = d.length - 1; i >= 0; i--) {
    var n = d.codeUnitAt(i) - 48;
    if (alt) {
      n *= 2;
      if (n > 9) n -= 9;
    }
    sum += n;
    alt = !alt;
  }
  return sum % 10 == 0;
}

/// Whether `MM / YY` is a real month that has not expired yet.
bool isExpiryValid(String expiry, {DateTime? now}) {
  final d = digitsOnly(expiry);
  if (d.length != 4) return false;
  final month = int.parse(d.substring(0, 2));
  final year = 2000 + int.parse(d.substring(2));
  if (month < 1 || month > 12) return false;
  final today = now ?? DateTime.now();
  return year > today.year || (year == today.year && month >= today.month);
}

/// Formats a card number as groups of four (up to 19 digits).
String formatCardNumber(String v) {
  final d = digitsOnly(v);
  final capped = d.length > 19 ? d.substring(0, 19) : d;
  final buf = StringBuffer();
  for (var i = 0; i < capped.length; i++) {
    if (i > 0 && i % 4 == 0) buf.write(' ');
    buf.write(capped[i]);
  }
  return buf.toString();
}

/// Formats expiry as `MM / YY`.
String formatExpiry(String v) {
  final d = digitsOnly(v);
  final capped = d.length > 4 ? d.substring(0, 4) : d;
  return capped.length > 2
      ? '${capped.substring(0, 2)} / ${capped.substring(2)}'
      : capped;
}

/// Formats a Sri Lankan national mobile number as `7X XXX XXXX`.
String formatPhone(String v) {
  var d = digitsOnly(v);
  // A pasted or autofilled +94 number; no mobile number starts with 94.
  if (d.length >= 11 && d.startsWith('94')) d = d.substring(2);
  if (d.startsWith('0')) d = d.substring(1);
  if (d.length > 9) d = d.substring(0, 9);
  final parts = <String>[
    if (d.isNotEmpty) d.substring(0, d.length.clamp(0, 2)),
    if (d.length > 2) d.substring(2, d.length.clamp(2, 5)),
    if (d.length > 5) d.substring(5),
  ];
  return parts.join(' ');
}

/// Re-formats the field after every edit while keeping the caret at the end of
/// the typed digits.
class FormatterFor extends TextInputFormatter {
  const FormatterFor(this.format);
  final String Function(String) format;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = format(newValue.text);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Formats minor units as a grouped number, e.g. `2,020.00` (no currency).
String formatAmount(int amountMinor) {
  final negative = amountMinor < 0;
  final abs = amountMinor.abs();
  final whole = (abs ~/ 100).toString();
  final cents = (abs % 100).toString().padLeft(2, '0');
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ',',
  );
  return '${negative ? '-' : ''}$grouped.$cents';
}

/// Formats minor units as `LKR 2,020.00`.
String formatMoney(int amountMinor, String currency) =>
    '$currency ${formatAmount(amountMinor)}';
