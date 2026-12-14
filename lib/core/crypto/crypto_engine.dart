import 'dart:typed_data';

import '../constants.dart';

/// Argon2id key derivation configuration.
class KdfParams {
  const KdfParams({
    this.memoryKiB = PhantomConstants.defaultArgon2MemoryKiB,
    this.parallelism = PhantomConstants.defaultArgon2Parallelism,
    this.iterations = PhantomConstants.defaultArgon2Iterations,
  });

  /// Fast parameter set for unit and fuzz test suites.
  const KdfParams.fastForTesting()
      : memoryKiB = PhantomConstants.testArgon2MemoryKiB,
        parallelism = PhantomConstants.testArgon2Parallelism,
        iterations = PhantomConstants.testArgon2Iterations;

  final int memoryKiB;
  final int parallelism;
  final int iterations;
}

/// Detached AEAD encryption output (`tag || ciphertext`).
class AeadCiphertext {
  const AeadCiphertext({
    required this.tag,
    required this.ciphertext,
  });

  /// 16-byte Poly1305 authentication tag.
  final Uint8List tag;

  /// Encrypted payload bytes.
  final Uint8List ciphertext;
}

/// Thrown when Poly1305 authentication fails, indicating either a wrong
/// passphrase/domain tag or tampered sector ciphertext.
class PhantomAuthException implements Exception {
  const PhantomAuthException([this.message = 'Sector authentication failed']);

  final String message;

  @override
  String toString() => 'PhantomAuthException: $message';
}

/// Overwrites every byte of [buffer] with zeros in-place.
void zeroizeBytes(Uint8List buffer) {
  for (var i = 0; i < buffer.length; i++) {
    buffer[i] = 0;
  }
}

/// Derived key material for a mounted volume tier.
///
/// Caller MUST invoke [dispose] on dismount or panic to zero-fill all key
/// buffers in volatile memory.
class VolumeKeyMaterial {
  VolumeKeyMaterial({
    required this.encryptionKey,
    required this.permutationKey,
    required this.volumeEpoch,
  })  : assert(encryptionKey.length == PhantomConstants.keyBytes),
        assert(permutationKey.length == PhantomConstants.keyBytes);

  /// $K_{\text{enc}}$ (256-bit XChaCha20-Poly1305 sector key).
  final Uint8List encryptionKey;

  /// $K_{\text{perm}}$ (256-bit 4-round balanced Feistel permutation key).
  final Uint8List permutationKey;

  /// Volume epoch salt (16 bytes) bound into deterministic nonces.
  final Uint8List volumeEpoch;

  bool _disposed = false;
  bool get isDisposed => _disposed;

  /// Immediately overwrites all volatile key buffers with zeros.
  void dispose() {
    if (_disposed) return;
    zeroizeBytes(encryptionKey);
    zeroizeBytes(permutationKey);
    zeroizeBytes(volumeEpoch);
    _disposed = true;
  }
}

/// Pure-Dart cryptographic primitive abstraction.
///
/// Implemented in production by `SodiumCryptoEngine` (libsodium native FFI via
/// `sodium_libs`) and in pure Dart by `DartCryptoEngine` for host-side testing,
/// KAT verification, and fallback environments.
abstract class PhantomCryptoEngine {
  /// Cryptographically secure random bytes of length [length].
  Uint8List randomBytes(int length);

  /// Keyed or unkeyed BLAKE2b hash with customizable output length [outLen] (1..64).
  Uint8List blake2b(
    Uint8List message, {
    int outLen = 32,
    Uint8List? key,
  });

  /// XChaCha20-Poly1305 IETF detached encryption.
  AeadCiphertext aeadEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List nonce,
    Uint8List? associatedData,
  });

  /// XChaCha20-Poly1305 IETF detached decryption.
  /// Throws [PhantomAuthException] on tag mismatch.
  Uint8List aeadDecrypt({
    required Uint8List ciphertext,
    required Uint8List tag,
    required Uint8List key,
    required Uint8List nonce,
    Uint8List? associatedData,
  });

  /// Derives raw bytes using Argon2id from [passphraseBytes] and 16-byte [salt].
  Uint8List argon2id({
    required Uint8List passphraseBytes,
    required Uint8List salt,
    required int outLen,
    KdfParams params = const KdfParams(),
  });

  /// Overwrites [buffer] with zeros using the safest available primitive.
  void secureZeroMemory(Uint8List buffer) => zeroizeBytes(buffer);
}
