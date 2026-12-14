import 'dart:convert';
import 'dart:typed_data';

import '../constants.dart';
import 'crypto_engine.dart';

/// Stateless, zero-header key derivation for PhantomFS volumes.
///
/// Salts are derived deterministically from volume domain separation tags so
/// that zero plaintext salt or header metadata is ever written to disk.
class PhantomKeyDerivation {
  const PhantomKeyDerivation._();

  /// Derives a deterministic 16-byte Argon2id salt via
  /// `BLAKE2b-128("phantomfs-salt-v1:" + domainTag)`.
  static Uint8List deriveDomainSalt(
    String domainTag,
    PhantomCryptoEngine crypto,
  ) {
    final input = Uint8List.fromList(
      utf8.encode('phantomfs-salt-v1:$domainTag'),
    );
    return crypto.blake2b(input, outLen: PhantomConstants.kdfSaltBytes);
  }

  /// Derives volume key material ($K_{\text{enc}}$, $K_{\text{perm}}$, and
  /// `volumeEpoch`) using Argon2id followed by keyed BLAKE2b domain splitting.
  ///
  /// Intermediate passphrase bytes and master key material are securely zeroed
  /// before returning.
  static VolumeKeyMaterial deriveVolumeKeys({
    required String passphrase,
    required String domainTag,
    required PhantomCryptoEngine crypto,
    KdfParams params = const KdfParams(),
    void Function(double progress, String stage)? onProgress,
  }) {
    onProgress?.call(0.15, 'Domain-separated salt');
    final salt = deriveDomainSalt(domainTag, crypto);
    final passphraseBytes = Uint8List.fromList(utf8.encode(passphrase));
    Uint8List? master;

    try {
      master = crypto.argon2id(
        passphraseBytes: passphraseBytes,
        salt: salt,
        outLen: 64,
        params: params,
      );

      onProgress?.call(0.85, 'Deriving sector & Feistel keys');

      final encryptionKey = crypto.blake2b(
        Uint8List.fromList(utf8.encode('phantomfs-kenc-v1:$domainTag')),
        outLen: PhantomConstants.keyBytes,
        key: master,
      );
      final permutationKey = crypto.blake2b(
        Uint8List.fromList(utf8.encode('phantomfs-kperm-v1:$domainTag')),
        outLen: PhantomConstants.keyBytes,
        key: master,
      );
      final volumeEpoch = crypto.blake2b(
        Uint8List.fromList(utf8.encode('phantomfs-epoch-v1:$domainTag')),
        outLen: 16,
        key: master,
      );

      onProgress?.call(1.0, 'Keys ready');

      return VolumeKeyMaterial(
        encryptionKey: encryptionKey,
        permutationKey: permutationKey,
        volumeEpoch: volumeEpoch,
      );
    } finally {
      crypto.secureZeroMemory(passphraseBytes);
      if (master != null) {
        crypto.secureZeroMemory(master);
      }
    }
  }

  /// Derives a deterministic 24-byte XChaCha20-Poly1305 sector nonce via
  /// `BLAKE2b-192(encryptionKey || volumeEpoch || u64le(logicalBlockIndex) || u64le(writeGeneration))`.
  static Uint8List deriveSectorNonce({
    required Uint8List encryptionKey,
    required Uint8List volumeEpoch,
    required int logicalBlockIndex,
    required int writeGeneration,
    required PhantomCryptoEngine crypto,
  }) {
    final input = Uint8List(encryptionKey.length + volumeEpoch.length + 16);
    var offset = 0;
    input.setRange(offset, offset + encryptionKey.length, encryptionKey);
    offset += encryptionKey.length;
    input.setRange(offset, offset + volumeEpoch.length, volumeEpoch);
    offset += volumeEpoch.length;

    final trailing = ByteData.sublistView(input, offset, offset + 16);
    trailing.setUint64(0, logicalBlockIndex, Endian.little);
    trailing.setUint64(8, writeGeneration, Endian.little);

    try {
      return crypto.blake2b(input, outLen: PhantomConstants.nonceBytes);
    } finally {
      crypto.secureZeroMemory(input);
    }
  }
}
