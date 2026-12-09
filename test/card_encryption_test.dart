import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:onepay_ipg/onepay_ipg.dart';
import 'package:onepay_ipg/src/api/card_encryption.dart';
import 'package:onepay_ipg/src/api/card_route.dart';
import 'package:pointycastle/export.dart';

// A throwaway 2048-bit key pair made only for these tests.
const _publicPem = '''
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAzw1o75VDMOeGHewvwhIL
L10AkVAmkD8Cr8ojrGuGw7pawH+ZcMlgNRNtSqxncwgD0bpGncy7vg0Ho0yzR2ws
h+nN+5GaVs+jYHOEUyqDaDNz4zUo4rnvFJBJ06f+W7WMwcR/zafqY0ZU7qhzt6Tj
F7uY9D7nyT+mw1vI5ZtZEAAn4wbU/vcsOlH2Orz1bEJnNMM5jWL8aI7FXic4ymJb
i6vQgYFx0xffCfaRLOYSNKhXd6qxGFDZADFSs8LpPIfotNJZhpbqAimW/knBLCWH
yqS17a7G80DUWL3pEA2Cqx0AW4LGnEIjSxAj/G607s+70M2X3GM6ATMbGSOo7d34
bwIDAQAB
-----END PUBLIC KEY-----''';

BigInt _hex(String s) => BigInt.parse(s, radix: 16);

final _private = RSAPrivateKey(
  _hex(
    '00cf0d68ef954330e7861dec2fc2120b2f5d00915026903f02afca23ac6b86c3'
    'ba5ac07f9970c96035136d4aac67730803d1ba469dccbbbe0d07a34cb3476c2c'
    '87e9cdfb919a56cfa3607384532a83683373e33528e2b9ef149049d3a7fe5bb5'
    '8cc1c47fcda7ea634654eea873b7a4e317bb98f43ee7c93fa6c35bc8e59b5910'
    '0027e306d4fef72c3a51f63abcf56c426734c3398d62fc688ec55e2738ca625b'
    '8babd0818171d317df09f6912ce61234a85777aab11850d9003152b3c2e93c87'
    'e8b4d2598696ea022996fe49c12c2587caa4b5edaec6f340d458bde9100d82ab'
    '1d005b82c69c42234b1023fc6eb4eecfbbd0cd97dc633a01331b1923a8edddf8'
    '6f',
  ),
  _hex(
    '66a9808162a2092a92fe5d30a4ea6b6f558ec57e5750a85d7daa1d9c0d48a9dd'
    'c9c7aebcf70672547ec86f0122de0f784d522e5769bf2111b6daca5a0e2cddbb'
    '9a3b0ee47801593ce9c2fd367b5ae29cb8764cd273f0bb5197e57333d5d3c526'
    '00a19cb8ecec33c318b3a9048f670b4ea62ec5d436fb3b3b459c49f546dc9728'
    '878b741312dcb08861240b6a4ad658f8abba1f3460cc7eae99ab7767cf19a3d0'
    '4ce7c67c9a62824da76113ab71e66367f552161394d8d894192ee30e6a7ad374'
    'cc0ef58580ac051195d9b52a054fc5f97164f90e3711a1e9a078487911e2692b'
    'c9bfa7aa02d25299b947d3ba73d0ced6b755007803f9c08c2bd1d28d9211a8e1',
  ),
  _hex(
    '00f9d7112e5dc82eaf62ca19aed1fe285af8884caee7c271535bd89cac230cfe'
    '1591d48b5baa5956a7e3ef16e5505a584175a980450e96a46277548f1409b0d6'
    'fb3c129d584e6215e9d7c3408e639eb5ea5935e48f7c330c2a2ba67dee9c06bd'
    '8b38334750f3f23fcb68ead3ed30d4b00522c762818345cd989d710733d9ccbe'
    '71',
  ),
  _hex(
    '00d42846ceaab3c3efef3d6cd5153c8cbed3bc794f033a48f38378c12081aa20'
    '6a04c69380a1808a4fb913a41fc9b30f8d484093a51fa2124aa13d6113122d31'
    '82777f8e23286a61c32bb1c86f326d18705c0672e6856ba457d8bbad947614c5'
    '71ce1e0eef5cea6a3aeadc50783120a24a2028323e33e9bc3c0d80ec2137f754'
    'df',
  ),
);

String _decrypt(String b64) {
  final cipher = OAEPEncoding.withSHA1(RSAEngine())
    ..init(false, PrivateKeyParameter<RSAPrivateKey>(_private));
  return utf8.decode(cipher.process(Uint8List.fromList(base64Decode(b64))));
}

void main() {
  test('a wallet phone number decrypts to a JSON string', () {
    final out = encryptPhoneNumber('0772121315', publicKeyPem: _publicPem);
    expect(_decrypt(out), '"0772121315"');
  });

  const card = CardDetails(
    number: '4111111111111111',
    expiryMonth: 5,
    expiryYear: 2039,
    cvv: '123',
    holderName: '  john   doe ',
  );

  group('encryptCardDetails', () {
    test(
      'decrypts (OAEP, SHA-1, as the Go service does) to the JSON the card service expects',
      () {
        final plain = _decrypt(
          encryptCardDetails(card, publicKeyPem: _publicPem),
        );
        expect(
          plain,
          '{"month":"05","year":"39","nameOnCard":"JOHN DOE",'
          '"number":"4111111111111111","securityCode":"123"}',
        );
      },
    );

    test('is randomised and never contains the card number', () {
      final a = encryptCardDetails(card, publicKeyPem: _publicPem);
      final b = encryptCardDetails(card, publicKeyPem: _publicPem);
      expect(a, isNot(b));
      expect(a, isNot(contains('4111')));
      expect(base64Decode(a), hasLength(256));
    });

    test('a missing holder name is sent as an empty string', () {
      final plain = _decrypt(
        encryptCardDetails(
          const CardDetails(
            number: '4111111111111111',
            expiryMonth: 12,
            expiryYear: 2030,
            cvv: '123',
          ),
          publicKeyPem: _publicPem,
        ),
      );
      expect(jsonDecode(plain), containsPair('nameOnCard', ''));
    });

    test('the UAT key parses', () {
      expect(
        () => encryptCardDetails(
          card,
          publicKeyPem: OnepayEnvironment.sandbox.cardEncryptionPublicKey,
        ),
        returnsNormally,
      );
    });
  });

  group('CardRoute', () {
    test('Visa and Mastercard use the MASTERCARD gateway', () {
      final visa = CardRoute.forBrand(CardBrand.visa);
      expect(
        [visa.gatewayType, visa.cardType, visa.cardBrand],
        ['MASTERCARD', 'MASTERCARD', 'Visa'],
      );
      final mc = CardRoute.forBrand(CardBrand.mastercard);
      expect(
        [mc.gatewayType, mc.cardType, mc.cardBrand],
        ['MASTERCARD', 'MASTERCARD', 'MasterCard'],
      );
    });

    test('every other card uses NTB-AMEX and is labelled Amex', () {
      for (final b in [
        CardBrand.amex,
        CardBrand.diners,
        CardBrand.discover,
        null,
      ]) {
        final r = CardRoute.forBrand(b);
        expect(
          [r.gatewayType, r.cardType, r.cardBrand],
          ['NTB-AMEX', 'NTB', 'Amex'],
        );
      }
      expect(CardRoute.forNumber('378282246310005').gatewayType, 'NTB-AMEX');
      expect(CardRoute.forNumber('5555555555554444').cardBrand, 'MasterCard');
    });
  });
}
