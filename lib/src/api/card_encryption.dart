import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

import 'models.dart';

/// Encrypts card details for the Onepay card service.
///
/// The service expects the JSON
/// `{"month":"12","year":"39","nameOnCard":"JOHN DOE","number":"…","securityCode":"123"}`
/// encrypted with its RSA public key and base64 encoded. The service (Go
/// `rsa.DecryptOAEP(sha1.New(), …)`) uses OAEP with SHA-1 and MGF1-SHA-1; any
/// other hash fails to decrypt. Only the ciphertext ever leaves the device.
String encryptCardDetails(CardDetails card, {required String publicKeyPem}) =>
    _encryptJson({
      'month': card.expiryMonth.toString().padLeft(2, '0'),
      'year': (card.expiryYear % 100).toString().padLeft(2, '0'),
      'nameOnCard': _cleanName(card.holderName),
      'number': card.number,
      'securityCode': card.cvv,
    }, publicKeyPem);

/// Encrypts a wallet phone number for the FriMi service. It decrypts with the
/// same scheme and then parses JSON, so the plaintext is the quoted string
/// `"0772121315"`; bare digits would be read as a number and fail.
String encryptPhoneNumber(String phone, {required String publicKeyPem}) =>
    _encryptJson(phone, publicKeyPem);

String _encryptJson(Object value, String publicKeyPem) {
  final plain = utf8.encode(jsonEncode(value));
  final cipher = OAEPEncoding.withSHA1(RSAEngine())..init(
    true,
    PublicKeyParameter<RSAPublicKey>(_parsePublicKey(publicKeyPem)),
  );
  final out = _processInBlocks(cipher, Uint8List.fromList(plain));
  return base64Encode(out);
}

/// Upper-case, single spaces, at most 45 characters (the OAEP block is small:
/// 214 bytes for a 2048-bit key with SHA-1).
String _cleanName(String? name) {
  final cleaned = (name ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
  final upper = cleaned.toUpperCase();
  return upper.length > 45 ? upper.substring(0, 45) : upper;
}

Uint8List _processInBlocks(AsymmetricBlockCipher cipher, Uint8List input) {
  if (input.length > cipher.inputBlockSize) {
    throw ArgumentError('The value is too long to encrypt.');
  }
  return cipher.process(input);
}

/// Parses an X.509 `SubjectPublicKeyInfo` PEM (`BEGIN PUBLIC KEY`).
RSAPublicKey _parsePublicKey(String pem) {
  final body = pem
      .replaceAll(RegExp(r'-----(BEGIN|END) PUBLIC KEY-----'), '')
      .replaceAll(RegExp(r'\s'), '');
  final spki = ASN1Parser(base64Decode(body)).nextObject() as ASN1Sequence;
  final bits = spki.elements![1] as ASN1BitString;
  final key =
      ASN1Parser(Uint8List.fromList(bits.stringValues!)).nextObject()
          as ASN1Sequence;
  final modulus = (key.elements![0] as ASN1Integer).integer!;
  final exponent = (key.elements![1] as ASN1Integer).integer!;
  return RSAPublicKey(modulus, exponent);
}
