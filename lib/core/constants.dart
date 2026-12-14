/// Core architectural constants for PhantomFS.
///
/// Pure Dart only — zero `package:flutter` and zero `dart:io` imports.
abstract final class PhantomConstants {
  /// Physical sector size in bytes (4 KiB).
  static const int sectorSize = 4096;

  /// Poly1305 authentication tag length in bytes.
  static const int authTagBytes = 16;

  /// Encrypted payload bytes per physical sector (4096 - 16 = 4080).
  static const int sectorPayloadBytes = sectorSize - authTagBytes;

  /// XChaCha20-Poly1305 key length (256-bit).
  static const int keyBytes = 32;

  /// XChaCha20-Poly1305 nonce length (192-bit / 24 bytes).
  static const int nonceBytes = 24;

  /// Argon2id salt length (128-bit / 16 bytes, derived from domain tag).
  static const int kdfSaltBytes = 16;

  /// Production Argon2id parameters: 64 MiB, 4 lanes, 3 iterations.
  static const int defaultArgon2MemoryKiB = 65536;
  static const int defaultArgon2Parallelism = 4;
  static const int defaultArgon2Iterations = 3;

  /// Fast test-only Argon2id profile for unit/fuzz test execution speed.
  static const int testArgon2MemoryKiB = 256;
  static const int testArgon2Parallelism = 1;
  static const int testArgon2Iterations = 1;

  /// Default domain separation tags for multi-tier plausible deniability.
  static const String tier0DomainTag = 'phantomfs-v1-tier0';
  static const String tier1DomainTag = 'phantomfs-v1-tier1';
  static const String duressDomainTag = 'phantomfs-v1-duress';

  /// Superblock internal version tag (encrypted inside sector B_root, NEVER plaintext on disk).
  static const int superblockVersion = 1;

  /// Number of balanced Feistel rounds for sector dispersion.
  static const int feistelRounds = 4;

  /// Minimum total sectors in a valid container (64 sectors = 256 KiB).
  static const int minContainerSectors = 64;

  /// Default container size for mobile vault creation (2048 sectors = 8 MiB).
  static const int defaultContainerSectors = 2048;

  /// Default inner hidden volume reservation fraction (50% of logical capacity).
  static const double defaultHiddenReserveRatio = 0.5;
}
