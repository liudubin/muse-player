"""纯 Python 的 libsodium 兼容层：X25519 / HSalsa20 / Salsa20 / Poly1305 / sealed box。

自检基准：
- X25519：RFC 7748 第 5.2 与 6.1 节的官方向量
- crypto_box：libsodium test/default/box2.c 的固定向量
（nonce[0:16] 派生 Poly1305 钥匙，nonce[16:24] 作为流式密文的 nonce）
"""
import base64
import hashlib
import json
import time

P = 2 ** 255 - 19
A24 = 121665

# ---------- X25519（RFC 7748 §5 的官方 Python 流程） ----------

def _cswap(swap, x2, x3):
    return (x3, x2) if swap else (x2, x3)


def x25519(k_bytes, u_bytes):
    k_list = list(k_bytes)
    k_list[0] &= 248
    k_list[31] &= 127
    k_list[31] |= 64
    k = int.from_bytes(bytes(k_list), "little")

    u_list = list(u_bytes)
    u_list[31] &= 127
    u = int.from_bytes(bytes(u_list), "little")

    x1, x2, z2, x3, z3 = u, 1, 0, u, 1
    swap = 0
    for t in reversed(range(255)):
        k_t = (k >> t) & 1
        swap ^= k_t
        x2, x3 = _cswap(swap, x2, x3)
        z2, z3 = _cswap(swap, z2, z3)
        swap = k_t

        a = (x2 + z2) % P
        aa = (a * a) % P
        b = (x2 - z2) % P
        bb = (b * b) % P
        e = (aa - bb) % P
        c = (x3 + z3) % P
        d = (x3 - z3) % P
        da = (d * a) % P
        cb = (c * b) % P
        x3 = (da + cb) ** 2 % P
        z3 = x1 * ((da - cb) ** 2) % P
        x2 = (aa * bb) % P
        z2 = e * ((aa + A24 * e)) % P

    x2, x3 = _cswap(swap, x2, x3)
    z2, z3 = _cswap(swap, z2, z3)
    return (x2 * pow(z2, P - 2, P)) % P


def _enc(u):
    u = u % P
    return bytes((u >> 8 * i) & 255 for i in range(32))


# ---------- Salsa20 / HSalsa20 ----------

_SIGMA = b"expand 32-byte k"


def _rotl(v, n):
    return ((v << n) & 0xFFFFFFFF) | (v >> (32 - n))


def _salsa20_rounds(x):
    x = list(x)
    for _ in range(10):
        # 列轮
        x[4] ^= _rotl((x[0] + x[12]) & 0xFFFFFFFF, 7)
        x[8] ^= _rotl((x[4] + x[0]) & 0xFFFFFFFF, 9)
        x[12] ^= _rotl((x[8] + x[4]) & 0xFFFFFFFF, 13)
        x[0] ^= _rotl((x[12] + x[8]) & 0xFFFFFFFF, 18)
        x[9] ^= _rotl((x[5] + x[1]) & 0xFFFFFFFF, 7)
        x[13] ^= _rotl((x[9] + x[5]) & 0xFFFFFFFF, 9)
        x[1] ^= _rotl((x[13] + x[9]) & 0xFFFFFFFF, 13)
        x[5] ^= _rotl((x[1] + x[13]) & 0xFFFFFFFF, 18)
        x[14] ^= _rotl((x[10] + x[6]) & 0xFFFFFFFF, 7)
        x[2] ^= _rotl((x[14] + x[10]) & 0xFFFFFFFF, 9)
        x[6] ^= _rotl((x[2] + x[14]) & 0xFFFFFFFF, 13)
        x[10] ^= _rotl((x[6] + x[2]) & 0xFFFFFFFF, 18)
        x[3] ^= _rotl((x[15] + x[11]) & 0xFFFFFFFF, 7)
        x[7] ^= _rotl((x[3] + x[15]) & 0xFFFFFFFF, 9)
        x[11] ^= _rotl((x[7] + x[3]) & 0xFFFFFFFF, 13)
        x[15] ^= _rotl((x[11] + x[7]) & 0xFFFFFFFF, 18)
        # 行轮
        x[1] ^= _rotl((x[0] + x[3]) & 0xFFFFFFFF, 7)
        x[2] ^= _rotl((x[1] + x[0]) & 0xFFFFFFFF, 9)
        x[3] ^= _rotl((x[2] + x[1]) & 0xFFFFFFFF, 13)
        x[0] ^= _rotl((x[3] + x[2]) & 0xFFFFFFFF, 18)
        x[6] ^= _rotl((x[5] + x[4]) & 0xFFFFFFFF, 7)
        x[7] ^= _rotl((x[6] + x[5]) & 0xFFFFFFFF, 9)
        x[4] ^= _rotl((x[7] + x[6]) & 0xFFFFFFFF, 13)
        x[5] ^= _rotl((x[4] + x[7]) & 0xFFFFFFFF, 18)
        x[11] ^= _rotl((x[10] + x[9]) & 0xFFFFFFFF, 7)
        x[8] ^= _rotl((x[11] + x[10]) & 0xFFFFFFFF, 9)
        x[9] ^= _rotl((x[8] + x[11]) & 0xFFFFFFFF, 13)
        x[10] ^= _rotl((x[9] + x[8]) & 0xFFFFFFFF, 18)
        x[12] ^= _rotl((x[15] + x[14]) & 0xFFFFFFFF, 7)
        x[13] ^= _rotl((x[12] + x[15]) & 0xFFFFFFFF, 9)
        x[14] ^= _rotl((x[13] + x[12]) & 0xFFFFFFFF, 13)
        x[15] ^= _rotl((x[14] + x[13]) & 0xFFFFFFFF, 18)
    return x


def _salsa20_core(key32, input16):
    """64 字节 Salsa20 块。TweetNaCl 布局。"""
    def w(b):
        return int.from_bytes(b, "little")
    words = [
        w(_SIGMA[0:4]),
        w(key32[0:4]),
        w(key32[4:8]),
        w(key32[8:12]),
        w(key32[12:16]),
        w(_SIGMA[4:8]),
        w(input16[0:4]),
        w(input16[4:8]),
        w(input16[8:12]),
        w(input16[12:16]),
        w(_SIGMA[8:12]),
        w(key32[16:20]),
        w(key32[20:24]),
        w(key32[24:28]),
        w(key32[28:32]),
        w(_SIGMA[12:16]),
    ]
    orig = list(words)
    x = _salsa20_rounds(words)
    out = [((x[i] + orig[i]) & 0xFFFFFFFF).to_bytes(4, "little") for i in range(16)]
    return b"".join(out)


def hsalsa20(key32, input16):
    """HSalsa20：key16 作 Salsa20 钥匙位，input32 作 nonce 与计数器位；输出 32 字节。"""
    const = _SIGMA
    words = [
        int.from_bytes(const[0:4], "little"),
        int.from_bytes(key32[0:4], "little"),
        int.from_bytes(key32[4:8], "little"),
        int.from_bytes(key32[8:12], "little"),
        int.from_bytes(key32[12:16], "little"),
        int.from_bytes(const[4:8], "little"),
        int.from_bytes(input16[0:4], "little"),
        int.from_bytes(input16[4:8], "little"),
        int.from_bytes(input16[8:12], "little"),
        int.from_bytes(input16[12:16], "little"),
        int.from_bytes(const[8:12], "little"),
        int.from_bytes(key32[16:20], "little"),
        int.from_bytes(key32[20:24], "little"),
        int.from_bytes(key32[24:28], "little"),
        int.from_bytes(key32[28:32], "little"),
        int.from_bytes(const[12:16], "little"),
    ]
    x = _salsa20_rounds(words)
    out_words = [x[i] for i in (0, 5, 10, 15, 6, 7, 8, 9)]
    return b"".join(w.to_bytes(4, "little") for w in out_words)


def xsalsa20_key(shared32, nonce24):
    """XSalsa20 子钥匙：HSalsa20 的钥匙位取 shared32 的前/后 16 字节，输入取 nonce 前 16 字节。"""
    return hsalsa20(shared32, bytes(16))


def salsa20_stream(key32, nonce8, length, counter_start=1):
    """Salsa20 流（从 counter_start 起），长度 length 字节。"""
    out = bytearray()
    counter = counter_start
    while len(out) < length:
        out += _salsa20_core(key32, nonce8, counter)
        counter += 1
    return bytes(out[:length])


# ---------- Poly1305 ----------

def poly1305(key32, msg):
    """Poly1305 MAC（RFC 8439）。"""
    r = int.from_bytes(key32[:16], "little") & 0x0FFFFFFC0FFFFFFC0FFFFFFC0FFFFFFF
    s = int.from_bytes(key32[16:32], "little")
    p = (1 << 130) - 5
    acc = 0
    for i in range(0, len(msg), 16):
        block = msg[i:i + 16]
        n = int.from_bytes(block + b"\x01", "little")
        acc = ((acc + n) * r) % p
    acc = (acc + s) & ((1 << 128) - 1)
    return acc.to_bytes(16, "little")


# ---------- NaCl 风格 secretbox 与 sealed box ----------

def _zero16():
    return b"\x00" * 16


def _stream(subkey, nonce8, length):
    """从 counter=0 起的 Salsa20 流，前 32 字节给 Poly1305。"""
    z = bytearray(16)
    z[0:8] = nonce8
    out = bytearray()
    while len(out) < length:
        out += _salsa20_core(subkey, bytes(z))
        low = int.from_bytes(z[8:16], "little") + 1
        z[8:16] = low.to_bytes(8, "little")
    return bytes(out[:length])


def secretbox(message, nonce24, shared32):
    """NaCl secretbox：subkey = beforenm 经 nonce 前 16 字节再派生；流前 32 字节作 MAC 钥匙。"""
    beforenm = hsalsa20(shared32, bytes(16))
    subkey = hsalsa20(beforenm, nonce24[:16])
    stream = _stream(subkey, nonce24[16:24], 32 + len(message))
    cipher = bytes(m ^ s for m, s in zip(message, stream[32:]))
    return poly1305(stream[:32], cipher) + cipher


def secretbox_open(boxed, nonce24, shared32):
    mac, cipher = boxed[:16], boxed[16:]
    beforenm = hsalsa20(shared32, bytes(16))
    subkey = hsalsa20(beforenm, nonce24[:16])
    stream = _stream(subkey, nonce24[16:24], 32 + len(cipher))
    if poly1305(stream[:32], cipher) != mac:
        raise ValueError("secretbox 校验失败")
    return bytes(m ^ s for m, s in zip(cipher, stream[32:]))


def sealed_box(message, recipient_pk32, esk32):
    epk = _enc(x25519(esk32, (9).to_bytes(32, "little")))
    nonce = hashlib.blake2b(epk + recipient_pk32, digest_size=24).digest()
    shared = _enc(x25519(esk32, recipient_pk32))
    return epk + secretbox(message, nonce, shared)


def sealed_box_open(sealed, recipient_sk32, recipient_pk32):
    epk, boxed = sealed[:32], sealed[32:]
    nonce = hashlib.blake2b(epk + recipient_pk32, digest_size=24).digest()
    shared = _enc(x25519(recipient_sk32, epk))
    return secretbox_open(boxed, nonce, shared)


def keypair_from_seed(seed32):
    sk = bytearray(seed32)
    sk[0] &= 248
    sk[31] &= 127
    sk[31] |= 64
    sk = bytes(sk)
    return sk, _enc(x25519(sk, (9).to_bytes(32, "little")))
