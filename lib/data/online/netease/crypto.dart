import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';

/// 网易云接口的参数加密。
///
/// 网页端（weapi）：明文先按固定密钥 AES-CBC 加一次，再按随机密钥加一次；
/// 随机密钥本身用 RSA 公钥加密后一起发。服务端用私钥解出随机密钥，再解两层。
/// 移动端（eapi）：只要一次 AES-ECB，密钥固定；请求头里带 cookie。
///
/// 这里只做加密，不管 cookie、签名与设备信息——那些在调用方按接口拼。
class NetEaseCrypto {
  NetEaseCrypto({Random? random}) : _random = random ?? Random.secure();

  static const iv = '0102030405060708';
  static const presetKey = '0CoJUm6Qyw8W8jud';
  static const eapiKey = 'e82ckenh8dichen8';
  static const linuxapiKey = 'rFgB&h#%2?^eDg:Q';
  static const base62 =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  /// 1024 位 RSA 公钥（PEM 里的 base64 本体，不含头尾）。
  static const publicKeyBody =
      'MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQDgtQn2JZ34ZC28NWYpAUd98iZ37BUrX/aKzmFbt7clFSs6sXqHauqKWqdtLkF2KexO40H1YTX8z2lSgBBOAxLsvaklV8k4cBFK9snQXE9/DDaFt6Rr7iVZMldczhC0JNgTz+SHXT6CBHuX3e9SdB1Ua44oncaTWz7OBGLbCiK45wIDAQAB';

  final Random _random;

  /// 网页端的请求体：`params` 与 `encSecKey` 两个字段。
  Map<String, String> weapi(Object object) {
    final text = jsonEncode(object);
    final secretKey = List.generate(
      16,
      (_) => base62[_random.nextInt(base62.length)],
    ).join();
    final first = _aesCbc(text, presetKey);
    final params = _aesCbc(first, secretKey);
    // 随机密钥反过来再做 RSA：服务端会先把解出来的字节反转。
    final encSecKey = _rsa(secretKey.split('').reversed.join());
    return {'params': params, 'encSecKey': encSecKey};
  }

  /// 移动端的请求体：一个 AES-ECB 的 `params`，输出大写十六进制。
  String eapi(Object object) => _aesEcbHex(jsonEncode(object), eapiKey);

  /// Linux 客户端的请求体：一个 AES-ECB 的 `eparams`，输出大写十六进制。
  String linuxapi(Object object) => _aesEcbHex(jsonEncode(object), linuxapiKey);

  /// RSA 公钥的模与指数，从 DER 里读出来；公钥固定，解析一次就够。
  static final (BigInt modulus, BigInt exponent) publicKey = _parsePublicKey();

  static (BigInt, BigInt) _parsePublicKey() {
    // SubjectPublicKeyInfo：外层 SEQUENCE { 算法标识, BIT STRING{ 内层 SEQUENCE{ 模, 指数 } } }。
    // 要剥两层才到 RSA 的模与指数。
    final parser = ASN1Parser(base64.decode(publicKeyBody));
    final outer = parser.nextObject() as ASN1Sequence;
    final bitString = outer.elements![1] as ASN1BitString;
    // valueBytes 的第一个字节是「未用位数」，pointycastle 不认这个 tag；跳过它再解析。
    final innerBytes = bitString.valueBytes!.sublist(1);
    final inner = ASN1Parser(innerBytes).nextObject() as ASN1Sequence;
    final modulus = (inner.elements![0] as ASN1Integer).integer!;
    final exponent = (inner.elements![1] as ASN1Integer).integer!;
    return (modulus, exponent);
  }

  static String _aesCbc(String plain, String key) {
    final cipher =
        PaddedBlockCipherImpl(PKCS7Padding(), CBCBlockCipher(AESEngine()))
          ..init(
            true,
            PaddedBlockCipherParameters<ParametersWithIV<KeyParameter>, Null>(
              ParametersWithIV(KeyParameter(utf8.encode(key)), utf8.encode(iv)),
              null,
            ),
          );
    return base64.encode(_run(cipher, utf8.encode(plain)));
  }

  static String _aesEcbHex(String plain, String key) {
    final cipher =
        PaddedBlockCipherImpl(PKCS7Padding(), ECBBlockCipher(AESEngine()))
          ..init(
            true,
            PaddedBlockCipherParameters<KeyParameter, Null>(
              KeyParameter(utf8.encode(key)),
              null,
            ),
          );
    return _run(
      cipher,
      utf8.encode(plain),
    ).map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();
  }

  static Uint8List _run(PaddedBlockCipher cipher, Uint8List input) {
    return cipher.process(input);
  }

  /// RSA 无填充加密：把明文当大整数做模幂，输出十六进制。
  /// 公钥是 1024 位，明文不够长时前面补零——与服务端一致。
  static String _rsa(String plain) {
    final (modulus, exponent) = publicKey;
    final bytes = utf8.encode(plain);
    // 128 字节的块，明文右对齐（前面补零）。
    final block = Uint8List(128);
    block.setRange(128 - bytes.length, 128, bytes);
    var m = BigInt.zero;
    for (final b in block) {
      m = (m << 8) | BigInt.from(b);
    }
    final c = m.modPow(exponent, modulus);
    return c.toRadixString(16).padLeft(256, '0');
  }
}
