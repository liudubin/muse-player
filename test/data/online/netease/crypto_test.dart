import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/online/netease/crypto.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

void main() {
  group('NetEaseCrypto.weapi', () {
    test('输出 params 与 encSecKey 两个字段，RSA 固定 256 位十六进制', () {
      final body = NetEaseCrypto().weapi({'s': '夜车窗外', 'type': 1});
      expect(body.keys, containsAll(['params', 'encSecKey']));
      expect(body['encSecKey'], hasLength(256));
      expect(body['params'], isNotEmpty);
    });

    test('params 能用随机密钥解回第一层，再用固定密钥解回明文', () {
      const seed = 42;
      final body = NetEaseCrypto(random: Random(seed)).weapi({'hello': '世界'});
      final first = _aesCbcDecrypt(
        base64.decode(body['params']!),
        _secretKeyFor(seed),
      );
      final plain = _aesCbcDecrypt(
        base64.decode(utf8.decode(first)),
        NetEaseCrypto.presetKey,
      );
      expect(utf8.decode(plain), '{"hello":"世界"}');
    });

    test('每次的随机密钥不同', () {
      final crypto = NetEaseCrypto();
      expect(
        crypto.weapi({'x': 1})['encSecKey'],
        isNot(crypto.weapi({'x': 1})['encSecKey']),
      );
    });

    test('encSecKey 落在 RSA 模范围内', () {
      final body = NetEaseCrypto(random: Random(7)).weapi({'x': 1});
      final c = BigInt.parse(body['encSecKey']!, radix: 16);
      final parser = ASN1Parser(base64.decode(NetEaseCrypto.publicKeyBody));
      final seq = parser.nextObject() as ASN1Sequence;
      final n = (seq.elements![0] as ASN1Integer).integer!;
      expect(c, greaterThan(BigInt.zero));
      expect(c, lessThan(n));
    });
  });

  group('NetEaseCrypto.eapi', () {
    test('输出大写十六进制，能用同一密钥解回', () {
      final encrypted = NetEaseCrypto().eapi({'id': '123'});
      expect(encrypted, matches(RegExp(r'^[0-9A-F]+$')));
      final plain = _aesEcbDecrypt(
        _hexToBytes(encrypted),
        NetEaseCrypto.eapiKey,
      );
      expect(utf8.decode(plain), '{"id":"123"}');
    });
  });

  group('NetEaseCrypto.linuxapi', () {
    test('密钥不同，输出不同', () {
      final crypto = NetEaseCrypto();
      expect(crypto.linuxapi({'a': 1}), isNot(crypto.eapi({'a': 1})));
    });
  });
}

/// 与 Random(seed) 同序列生成 16 位 base62 字符串。
String _secretKeyFor(int seed) {
  final random = Random(seed);
  const base62 =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  return List.generate(16, (_) => base62[random.nextInt(base62.length)]).join();
}

Uint8List _aesCbcDecrypt(Uint8List cipherText, String key) {
  final cipher =
      PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))..init(
        false,
        PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
          ParametersWithIV(
            KeyParameter(utf8.encode(key)),
            utf8.encode(NetEaseCrypto.iv),
          ),
          null,
        ),
      );
  final out = Uint8List(cipher.getOutputSize(cipherText.length));
  var len = cipher.processBlock(cipherText, 0, cipherText.length, out, 0);
  len += cipher.doFinal(out, len);
  return out.sublist(0, len);
}

Uint8List _aesEcbDecrypt(Uint8List cipherText, String key) {
  final cipher =
      PaddedBlockCipherImpl(PKCS7Padding(), ECBBlockCipher(AESEngine()))..init(
        false,
        PaddedBlockCipherParameters<KeyParameter, Null>(
          KeyParameter(utf8.encode(key)),
          null,
        ),
      );
  final out = Uint8List(cipher.getOutputSize(cipherText.length));
  var len = cipher.processBlock(cipherText, 0, cipherText.length, out, 0);
  len += cipher.doFinal(out, len);
  return out.sublist(0, len);
}

Uint8List _hexToBytes(String hex) => Uint8List.fromList([
  for (var i = 0; i < hex.length; i += 2)
    int.parse(hex.substring(i, i + 2), radix: 16),
]);
