"""Creates the local HTTPS certificate, with the standard library only.

The game's login library only speaks HTTPS and checks certificates. Each computer gets
its own key, kept in server/data, and the certificate is only valid for 127.0.0.1.
"""
import base64
import hashlib
import secrets
import time
from pathlib import Path


def _prime(bits):
    while True:
        n = secrets.randbits(bits) | (3 << (bits - 2)) | 1
        if all(n % p for p in (3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37)) and _probably_prime(n) \
                and (n - 1) % 65537:
            return n


def _probably_prime(n, rounds=40):
    d, s = n - 1, 0
    while d % 2 == 0:
        d, s = d // 2, s + 1
    for _ in range(rounds):  # Miller-Rabin
        x = pow(secrets.randbelow(n - 3) + 2, d, n)
        if x in (1, n - 1):
            continue
        for _ in range(s - 1):
            x = x * x % n
            if x == n - 1:
                break
        else:
            return False
    return True


# ---- DER encoding ----

def _der(tag, *parts):
    body = b"".join(parts)
    size = len(body)
    if size < 128:
        return bytes((tag, size)) + body
    length = size.to_bytes((size.bit_length() + 7) // 8, "big")
    return bytes((tag, 0x80 | len(length))) + length + body


def _int(n):
    return _der(0x02, n.to_bytes(n.bit_length() // 8 + 1, "big"))


def _seq(*parts):
    return _der(0x30, *parts)


def _oid(hexa):
    return _der(0x06, bytes.fromhex(hexa))


def _time(seconds):
    return _der(0x17, time.strftime("%y%m%d%H%M%SZ", time.gmtime(seconds)).encode())


def _pem(name, data):
    text = base64.encodebytes(data).decode().replace("\n", "")
    lines = "\n".join(text[i:i + 64] for i in range(0, len(text), 64))
    return f"-----BEGIN {name}-----\n{lines}\n-----END {name}-----\n"


def create(bits=2048, years=10):
    """Return (certificate, key) as PEM text."""
    e = 65537
    p, q = _prime(bits // 2), _prime(bits // 2)
    n, d = p * q, pow(e, -1, (p - 1) * (q - 1))
    key = _seq(_int(0), *map(_int, (n, e, d, p, q, d % (p - 1), d % (q - 1), pow(q, -1, p))))

    null = _der(0x05)
    sha256_rsa = _seq(_oid("2a864886f70d01010b"), null)
    name = _seq(_der(0x31, _seq(_oid("550403"), _der(0x0C, b"PragueAfterDark local server"))))
    public = _seq(_seq(_oid("2a864886f70d010101"), null), _der(0x03, b"\0", _seq(_int(n), _int(e))))
    extensions = _der(0xA3, _seq(
        _seq(_oid("551d13"), _der(0x01, b"\xff"), _der(0x04, _seq())),  # cannot sign others
        _seq(_oid("551d11"), _der(0x04, _seq(_der(0x87, bytes((127, 0, 0, 1))))))))
    now = time.time()
    body = _seq(_der(0xA0, _int(2)), _int(secrets.randbits(120) + 1), sha256_rsa, name,
                _seq(_time(now - 86400), _time(now + years * 365 * 86400)), name, public, extensions)

    digest = _seq(_seq(_oid("608648016503040201"), null), _der(0x04, hashlib.sha256(body).digest()))
    size = bits // 8
    padded = b"\0\1" + b"\xff" * (size - len(digest) - 3) + b"\0" + digest
    signature = pow(int.from_bytes(padded, "big"), d, n).to_bytes(size, "big")
    certificate = _seq(body, sha256_rsa, _der(0x03, b"\0", signature))
    return _pem("CERTIFICATE", certificate), _pem("RSA PRIVATE KEY", key)


def ensure(folder):
    """Return the paths of the certificate and its key, creating them the first time."""
    folder = Path(folder)
    cert, key = folder / "local_cert.pem", folder / "local_key.pem"
    if not (cert.exists() and key.exists()):
        folder.mkdir(parents=True, exist_ok=True)
        cert_text, key_text = create()
        key.write_text(key_text)
        cert.write_text(cert_text)
    return cert, key
