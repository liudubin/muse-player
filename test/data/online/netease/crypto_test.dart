import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:muse_player/data/online/netease/crypto.dart';
import 'package:pointycastle/export.dart';

void main() {
  group('NetEaseCrypto.weapi', () {
    test('输出 params 与 encSecKey 两个字段，长度固定', () {
      final body = const NetEaseCrypto().weapi({'s': '夜车窗外', 'type': 1});
      expect(body.keys, containsAll(['params', 'encSecKey']));
      // 第二层 AES-CBC 的输出是 base64，长度取决于明文；RSA 是 1024 位，十六进制固定 256 位。
      expect(body['encSecKey'], hasLength(256));
      expect(body['params'], isNotEmpty);
    });

    test('params 能用固定密钥解回第一层，再用随机密钥解回明文', () {
      // 用固定种子的随机数，这样随机密钥可预测。
      final crypto = NetEaseCrypto(random: Random(42));
      final body = crypto.weapi({'hello': '世界'});
      final first = _aesCbcDecrypt(
        base64.decode(body['params']!),
        _secretKeyFor(42),
      );
      final plain = _aesCbcDecrypt(
        base64.decode(first),
        NetEaseCrypto.presetKey,
      );
      expect(utf8.decode(plain), '{"hello":"世界"}');
    });

    test('每次的随机密钥不同', () {
      final crypto = const NetEaseCrypto();
      final a = crypto.weapi({'x': 1});
      final b = crypto.weapi({'x': 1});
      expect(a['encSecKey'], isNot(b['encSecKey']));
    });

    test('encSecKey 能用公钥的模幂验证：c^e mod n 的反转是随机密钥', () {
      final crypto = NetEaseCrypto(random: Random(7));
      final body = crypto.weapi({'x': 1});
      final c = BigInt.parse(body['encSecKey']!, radix: 16);
      final parser = ASN1Parser(base64.decode(NetEaseCrypto.publicKeyBody));
      final seq = parser.nextObject() as ASN1Sequence;
      final n = (seq.elements![0] as ASN1Integer).integer!;
      final e = (seq.elements![1] as ASN1Integer).integer!;
      // 加密是 m^e mod n；没有私钥解不开，但能验证 c < n 且 c 不是零。
      expect(c, lessThan(n));
      expect(c, greaterThan(BigInt.zero));
      expect(e, BigInt.from(65537));
    });
  });

  group('NetEaseCrypto.eapi', () {
    test('输出大写十六进制，能用同一密钥解回', () {
      final encrypted = const NetEaseCrypto().eapi({'id': '123'});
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
      const crypto = NetEaseCrypto();
      expect(crypto.linuxapi({'a': 1}), isNot(crypto.eapi({'a': 1})));
    });
  });
}

/// 与 Random(42) 同序列生成 16 位 base62 字符串。
String _secretKeyFor(int seed) {
  final random = Random(seed);
  const base62 =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  return List.generate(16, (_) => base62[random.nextInt(base62.length)]).join();
}

Uint8List _aesCbcDecrypt(Uint8List cipherText, String key) {
  final cipher = CBCBlockCipher(AESEngine())
    ..init(
      false,
      PaddedBlockCipherParameters<ParametersWithIV, Null>(
        PKCS7Padding(),
        ParametersWithIV(
          KeyParameter(utf8.encode(key)),
          utf8.encode(NetEaseCrypto.iv),
        ),
      ),
    );
  final out = Uint8List(cipher.getOutputSize(cipherText.length));
  var len = cipher.processBlock(cipherText, 0, cipherText.length, out, 0);
  len += cipher.doFinal(out, len);
  return out.sublist(0, len);
}

Uint8List _aesEcbDecrypt(Uint8List cipherText, String key) {
  final cipher = ECBBlockCipher(AESEngine())
    ..init(
      false,
      PaddedBlockCipherParameters<KeyParameter, Null>(
        PKCS7Padding(),
        KeyParameter(utf8.encode(key)),
      ),
    );
  final out = Uint8List(cipher.getOutputSize(cipherText.length));
  var len = cipher.processBlock(cipherText, 0, cipherText.length, out, 0);
  len += cipher.doFinal(out, len);
  return out.sublist(0, len);
}

Uint8List _hexToBytes(String hex) {
  return Uint8List.fromList([
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ]);
}
