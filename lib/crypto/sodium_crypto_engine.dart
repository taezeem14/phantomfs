import 'dart:typed_data';

import 'package:sodium_libs/sodium_libs_sumo.dart';

import '../core/crypto/crypto_engine.dart';
import 'pure_dart_crypto.dart';

/// Native libsodium-backed [PhantomCryptoEngine] using `sodium_libs` FFI.
///
/// Allocates temporary [SecureKey] buffers in locked native memory and disposes
/// every key deterministically in `finally` blocks.
class SodiumCryptoEngine extends PhantomCryptoEngine {
  SodiumCryptoEngine(this._sodium);

  final SodiumSumo _sodium;
  final DartCryptoEngine _pureFallback = DartCryptoEngine();

  /// Initializes native libsodium when available on the host/target OS,
  /// transparently falling back to [DartCryptoEngine] if native libsodium
  /// cannot be loaded (e.g., headless host test environments).
  static Future<PhantomCryptoEngine> createBestAvailable() async {
    try {
      final sodium = await SodiumSumoInit.init();
      return SodiumCryptoEngine(sodium);
    } catch (_) {
      return DartCryptoEngine();
    }
  }

  @override
  Uint8List randomBytes(int length) {
    if (length < 0) {
      throw ArgumentError.value(length, 'length', 'Must be non-negative');
    }
    if (length == 0) {
      return Uint8List(0);
    }
    return _sodium.randombytes.buf(length);
  }

  @override
  Uint8List blake2b(Uint8List message, {int outLen = 32, Uint8List? key}) {
    if (outLen < 1 || outLen > 64) {
      throw RangeError.range(outLen, 1, 64, 'outLen');
    }

    // libsodium's crypto_generichash enforces outLen >= 16 and keyLen >= 16.
    // Delegate shorter outputs (e.g. 8-byte Feistel PRF) to exact RFC 7693
    // BLAKE2b so both engines remain bit-for-bit identical across all lengths.
    final genericHash = _sodium.crypto.genericHash;
    final hasShortOutput = outLen < genericHash.bytesMin;
    final hasShortKey =
        key != null && key.isNotEmpty && key.length < genericHash.keyBytesMin;
    if (hasShortOutput || hasShortKey) {
      return _pureFallback.blake2b(message, outLen: outLen, key: key);
    }

    if (key != null && key.isNotEmpty) {
      final secureKey = _sodium.secureCopy(key);
      try {
        return genericHash(message: message, outLen: outLen, key: secureKey);
      } finally {
        secureKey.dispose();
      }
    }

    return genericHash(message: message, outLen: outLen);
  }

  @override
  AeadCiphertext aeadEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List nonce,
    Uint8List? associatedData,
  }) {
    final secureKey = _sodium.secureCopy(key);
    try {
      final detached = _sodium.crypto.aeadXChaCha20Poly1305IETF.encryptDetached(
        message: plaintext,
        nonce: nonce,
        key: secureKey,
        additionalData: associatedData,
      );
      return AeadCiphertext(tag: detached.mac, ciphertext: detached.cipherText);
    } finally {
      secureKey.dispose();
    }
  }

  @override
  Uint8List aeadDecrypt({
    required Uint8List ciphertext,
    required Uint8List tag,
    required Uint8List key,
    required Uint8List nonce,
    Uint8List? associatedData,
  }) {
    final secureKey = _sodium.secureCopy(key);
    try {
      return _sodium.crypto.aeadXChaCha20Poly1305IETF.decryptDetached(
        cipherText: ciphertext,
        mac: tag,
        nonce: nonce,
        key: secureKey,
        additionalData: associatedData,
      );
    } on SodiumException catch (e) {
      throw PhantomAuthException(
        e.originalMessage ?? 'Sector authentication failed',
      );
    } finally {
      secureKey.dispose();
    }
  }

  @override
  Uint8List argon2id({
    required Uint8List passphraseBytes,
    required Uint8List salt,
    required int outLen,
    KdfParams params = const KdfParams(),
  }) {
    final passwordView = passphraseBytes.buffer.asInt8List(
      passphraseBytes.offsetInBytes,
      passphraseBytes.lengthInBytes,
    );
    final memLimit = params.memoryKiB * 1024;
    final opsLimit = params.iterations;

    final derivedKey = _sodium.crypto.pwhash(
      outLen: outLen,
      password: passwordView,
      salt: salt,
      opsLimit: opsLimit,
      memLimit: memLimit,
      alg: CryptoPwhashAlgorithm.argon2id13,
    );
    try {
      return derivedKey.extractBytes();
    } finally {
      derivedKey.dispose();
    }
  }

  @override
  void secureZeroMemory(Uint8List buffer) => zeroizeBytes(buffer);
}
