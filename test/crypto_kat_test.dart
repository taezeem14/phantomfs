import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phantomfs/core/core.dart';
import 'package:phantomfs/crypto/pure_dart_crypto.dart';

Uint8List _hexToBytes(String hex) {
  final clean = hex.replaceAll(RegExp(r'\s+'), '');
  expect(clean.length % 2, 0);
  final out = Uint8List(clean.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _bytesToHex(Uint8List bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    sb.write(b.toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

/// Minimal concrete subclass to verify default [PhantomCryptoEngine.secureZeroMemory].
class _DefaultZeroizeCrypto extends DartCryptoEngine {
  void callBaseZeroize(Uint8List buffer) {
    // Call the base zeroizeBytes helper via super class contract.
    zeroizeBytes(buffer);
  }
}

void main() {
  late DartCryptoEngine crypto;

  setUp(() {
    crypto = DartCryptoEngine();
  });

  group('BLAKE2b Official KATs (RFC 7693)', () {
    test('empty message 64-byte digest matches RFC 7693', () {
      const expectedHex =
          '786a02f742015903c6c6fd852552d272912f4740e15847618a86e217f71f5419'
          'd25e1031afee585313896444934eb04b903a685b1448b755d56f701afe9be2ce';

      final digest = crypto.blake2b(Uint8List(0), outLen: 64);
      expect(digest.length, 64);
      expect(_bytesToHex(digest), expectedHex);
    });

    test('"abc" 64-byte digest matches RFC 7693 Appendix A', () {
      const expectedHex =
          'ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d1'
          '7d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923';

      final digest = crypto.blake2b(
        Uint8List.fromList(utf8.encode('abc')),
        outLen: 64,
      );
      expect(digest.length, 64);
      expect(_bytesToHex(digest), expectedHex);
    });

    test('multi-block message (>128 bytes) and keyed BLAKE2b KAT', () {
      // Official BLAKE2b-512 keyed KAT (blake2b-kat.txt):
      // empty input with 64-byte key 0x00, 0x01, ..., 0x3f.
      const expectedKeyedEmptyHex =
          '10ebb67700b1868efb4417987acf4690ae9d972fb7a590c2f02871799aaa4786'
          'b5e996e8f0f4eb981fc214b005f42d2ff4233499391653df7aefcbc13fc51568';
      final key64 = Uint8List.fromList(List<int>.generate(64, (i) => i));
      final keyedEmpty = crypto.blake2b(Uint8List(0), outLen: 64, key: key64);
      expect(_bytesToHex(keyedEmpty), expectedKeyedEmptyHex);

      // Official BLAKE2b-512 keyed KAT: 1-byte input [0x00] with key 0x00..0x3f.
      const expectedKeyedOneByteHex =
          '961f6dd1e4dd30f63901690c512e78e4b45e4742ed197c3c5e45c549fd25f2e4'
          '187b0bc9fe30492b16b0d0bc4ef9b0f34c7003fac09a5ef1532e69430234cebd';
      final keyedOne = crypto.blake2b(
        Uint8List.fromList(const <int>[0x00]),
        outLen: 64,
        key: key64,
      );
      expect(_bytesToHex(keyedOne), expectedKeyedOneByteHex);

      // Key sensitivity & multi-block (>256 bytes) determinism.
      final longMsg = Uint8List.fromList(
        List<int>.generate(300, (i) => (i * 37) & 0xFF),
      );
      final k1 = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final k2 = Uint8List.fromList(k1);
      k2[0] ^= 0x01;

      final h1 = crypto.blake2b(longMsg, outLen: 32, key: k1);
      final h1Again = crypto.blake2b(longMsg, outLen: 32, key: k1);
      final h2 = crypto.blake2b(longMsg, outLen: 32, key: k2);
      final hUnkeyed = crypto.blake2b(longMsg, outLen: 32);

      expect(h1, equals(h1Again));
      expect(h1, isNot(equals(h2)));
      expect(h1, isNot(equals(hUnkeyed)));
    });

    test('24-byte nonce digest (BLAKE2b-192) & parameter bounds', () {
      final msg = Uint8List.fromList(utf8.encode('phantomfs-nonce-input'));
      final nonce24 = crypto.blake2b(msg, outLen: PhantomConstants.nonceBytes);
      expect(nonce24.length, 24);

      final nonce24Repeat = crypto.blake2b(
        msg,
        outLen: PhantomConstants.nonceBytes,
      );
      expect(nonce24, equals(nonce24Repeat));

      // Changing output length produces distinct digest (parameter block encodes outLen).
      final digest32 = crypto.blake2b(msg, outLen: 32);
      expect(nonce24, isNot(equals(digest32.sublist(0, 24))));

      expect(() => crypto.blake2b(msg, outLen: 0), throwsRangeError);
      expect(() => crypto.blake2b(msg, outLen: 65), throwsRangeError);
      expect(
        () => crypto.blake2b(msg, outLen: 32, key: Uint8List(65)),
        throwsRangeError,
      );
      expect(() => crypto.randomBytes(-1), throwsArgumentError);
    });
  });

  group('XChaCha20-Poly1305 IETF KAT (draft-irtf-cfrg-xchacha-03 A.3.1)', () {
    test('exact encryption, tag, and decryption match RFC draft A.3.1', () {
      final key = _hexToBytes(
        '808182838485868788898a8b8c8d8e8f'
        '909192939495969798999a9b9c9d9e9f',
      );
      final nonce = _hexToBytes(
        '404142434445464748494a4b4c4d4e4f'
        '5051525354555657',
      );
      final aad = _hexToBytes('50515253c0c1c2c3c4c5c6c7');
      final plaintext = Uint8List.fromList(
        utf8.encode(
          "Ladies and Gentlemen of the class of '99: If I could offer you "
          'only one tip for the future, sunscreen would be it.',
        ),
      );
      const expectedCiphertextHex =
          'bd6d179d3e83d43b9576579493c0e939'
          '572a1700252bfaccbed2902c21396cbb'
          '731c7f1b0b4aa6440bf3a82f4eda7e39'
          'ae64c6708c54c216cb96b72e1213b452'
          '2f8c9ba40db5d945b11b69b982c1bb9e'
          '3f3fac2bc369488f76b2383565d3fff9'
          '21f9664c97637da9768812f615c68b13'
          'b52e';
      const expectedTagHex = 'c0875924c1c7987947deafd8780acf49';

      final encrypted = crypto.aeadEncrypt(
        plaintext: plaintext,
        key: key,
        nonce: nonce,
        associatedData: aad,
      );

      expect(encrypted.ciphertext.length, plaintext.length);
      expect(encrypted.tag.length, 16);
      expect(_bytesToHex(encrypted.ciphertext), expectedCiphertextHex);
      expect(_bytesToHex(encrypted.tag), expectedTagHex);

      // Round-trip decryption succeeds and restores exact plaintext.
      final decrypted = crypto.aeadDecrypt(
        ciphertext: encrypted.ciphertext,
        tag: encrypted.tag,
        key: key,
        nonce: nonce,
        associatedData: aad,
      );
      expect(decrypted, equals(plaintext));

      // Tampering AAD fails authentication.
      final badAad = Uint8List.fromList(aad);
      badAad[0] ^= 0x01;
      expect(
        () => crypto.aeadDecrypt(
          ciphertext: encrypted.ciphertext,
          tag: encrypted.tag,
          key: key,
          nonce: nonce,
          associatedData: badAad,
        ),
        throwsA(isA<PhantomAuthException>()),
      );

      // Parameter validation checks.
      expect(
        () => crypto.aeadEncrypt(
          plaintext: plaintext,
          key: Uint8List(16),
          nonce: nonce,
        ),
        throwsArgumentError,
      );
      expect(
        () => crypto.aeadEncrypt(
          plaintext: plaintext,
          key: key,
          nonce: Uint8List(12),
        ),
        throwsArgumentError,
      );
      expect(
        () => crypto.aeadDecrypt(
          ciphertext: encrypted.ciphertext,
          tag: Uint8List(8),
          key: key,
          nonce: nonce,
        ),
        throwsArgumentError,
      );
    });
  });

  group('Argon2id Key Derivation & Domain Separation', () {
    test('deterministic domain salt and domain-separated volume keys', () {
      const fastParams = KdfParams.fastForTesting();
      final progressEvents = <(double, String)>[];

      final salt0 = PhantomKeyDerivation.deriveDomainSalt(
        PhantomConstants.tier0DomainTag,
        crypto,
      );
      final salt1 = PhantomKeyDerivation.deriveDomainSalt(
        PhantomConstants.tier1DomainTag,
        crypto,
      );
      expect(salt0.length, PhantomConstants.kdfSaltBytes);
      expect(salt1.length, PhantomConstants.kdfSaltBytes);
      expect(salt0, isNot(equals(salt1)));

      final keysTier0 = PhantomKeyDerivation.deriveVolumeKeys(
        passphrase: 'correct-horse-battery-staple',
        domainTag: PhantomConstants.tier0DomainTag,
        crypto: crypto,
        params: fastParams,
        onProgress: (p, stage) => progressEvents.add((p, stage)),
      );
      final keysTier0Repeat = PhantomKeyDerivation.deriveVolumeKeys(
        passphrase: 'correct-horse-battery-staple',
        domainTag: PhantomConstants.tier0DomainTag,
        crypto: crypto,
        params: fastParams,
      );
      final keysTier1 = PhantomKeyDerivation.deriveVolumeKeys(
        passphrase: 'correct-horse-battery-staple',
        domainTag: PhantomConstants.tier1DomainTag,
        crypto: crypto,
        params: fastParams,
      );
      final keysDuress = PhantomKeyDerivation.deriveVolumeKeys(
        passphrase: 'correct-horse-battery-staple',
        domainTag: PhantomConstants.duressDomainTag,
        crypto: crypto,
        params: fastParams,
      );

      try {
        expect(progressEvents.length, greaterThanOrEqualTo(3));
        expect(progressEvents.last.$1, 1.0);

        // Deterministic derivation (zero salt needed on disk).
        expect(keysTier0.encryptionKey, equals(keysTier0Repeat.encryptionKey));
        expect(
          keysTier0.permutationKey,
          equals(keysTier0Repeat.permutationKey),
        );
        expect(keysTier0.volumeEpoch, equals(keysTier0Repeat.volumeEpoch));

        // Distinct subkeys within the same volume.
        expect(
          keysTier0.encryptionKey,
          isNot(equals(keysTier0.permutationKey)),
        );

        // Distinct K_enc, K_perm, and volumeEpoch across domain tags.
        expect(keysTier0.encryptionKey, isNot(equals(keysTier1.encryptionKey)));
        expect(
          keysTier0.permutationKey,
          isNot(equals(keysTier1.permutationKey)),
        );
        expect(keysTier0.volumeEpoch, isNot(equals(keysTier1.volumeEpoch)));
        expect(
          keysTier1.encryptionKey,
          isNot(equals(keysDuress.encryptionKey)),
        );

        // Distinct root superblock sectors B_root.
        final mapper0 = FeistelSectorMapper(
          permutationKey: keysTier0.permutationKey,
          totalSectors: 2048,
          crypto: crypto,
        );
        final mapper1 = FeistelSectorMapper(
          permutationKey: keysTier1.permutationKey,
          totalSectors: 2048,
          crypto: crypto,
        );
        expect(
          mapper0.rootSuperblockSector,
          isNot(equals(mapper1.rootSuperblockSector)),
        );

        // Sector nonce derivation is deterministic and generation-sensitive.
        final n0g0 = PhantomKeyDerivation.deriveSectorNonce(
          encryptionKey: keysTier0.encryptionKey,
          volumeEpoch: keysTier0.volumeEpoch,
          logicalBlockIndex: 0,
          writeGeneration: 0,
          crypto: crypto,
        );
        final n0g1 = PhantomKeyDerivation.deriveSectorNonce(
          encryptionKey: keysTier0.encryptionKey,
          volumeEpoch: keysTier0.volumeEpoch,
          logicalBlockIndex: 0,
          writeGeneration: 1,
          crypto: crypto,
        );
        final n1g0 = PhantomKeyDerivation.deriveSectorNonce(
          encryptionKey: keysTier0.encryptionKey,
          volumeEpoch: keysTier0.volumeEpoch,
          logicalBlockIndex: 1,
          writeGeneration: 0,
          crypto: crypto,
        );
        expect(n0g0.length, PhantomConstants.nonceBytes);
        expect(n0g0, isNot(equals(n0g1)));
        expect(n0g0, isNot(equals(n1g0)));
      } finally {
        keysTier0.dispose();
        keysTier0Repeat.dispose();
        keysTier1.dispose();
        keysDuress.dispose();
      }
    });

    test('non-trivial Argon2id parameters (m=512, p=2, t=2) sanity check', () {
      const nonTrivial = KdfParams(
        memoryKiB: 512,
        parallelism: 2,
        iterations: 2,
      );
      final passphrase = Uint8List.fromList(utf8.encode('phantom-secret'));
      final salt = Uint8List.fromList(List<int>.generate(16, (i) => i + 0x10));

      final derivedA = crypto.argon2id(
        passphraseBytes: passphrase,
        salt: salt,
        outLen: 64,
        params: nonTrivial,
      );
      final derivedB = crypto.argon2id(
        passphraseBytes: passphrase,
        salt: salt,
        outLen: 64,
        params: nonTrivial,
      );
      final derivedDiffPass = crypto.argon2id(
        passphraseBytes: Uint8List.fromList(utf8.encode('phantom-secreT')),
        salt: salt,
        outLen: 64,
        params: nonTrivial,
      );

      expect(derivedA.length, 64);
      expect(derivedA, equals(derivedB));
      expect(derivedA, isNot(equals(derivedDiffPass)));

      // Parameter validation checks.
      expect(
        () => crypto.argon2id(
          passphraseBytes: passphrase,
          salt: salt,
          outLen: 3,
          params: nonTrivial,
        ),
        throwsArgumentError,
      );
      expect(
        () => crypto.argon2id(
          passphraseBytes: passphrase,
          salt: Uint8List(7),
          outLen: 32,
          params: nonTrivial,
        ),
        throwsArgumentError,
      );
      expect(
        () => crypto.argon2id(
          passphraseBytes: passphrase,
          salt: salt,
          outLen: 32,
          params: const KdfParams(memoryKiB: 64, parallelism: 0, iterations: 1),
        ),
        throwsArgumentError,
      );
      expect(
        () => crypto.argon2id(
          passphraseBytes: passphrase,
          salt: salt,
          outLen: 32,
          params: const KdfParams(memoryKiB: 64, parallelism: 1, iterations: 0),
        ),
        throwsArgumentError,
      );
    });
  });

  group('Volatile Memory Zeroization', () {
    test(
      'secureZeroMemory, VolumeKeyMaterial.dispose, and VolatileFileBuffer.dispose wipe buffers',
      () {
        final secret = Uint8List.fromList(
          List<int>.generate(64, (i) => (i + 1) & 0xFF),
        );
        expect(secret.any((b) => b != 0), isTrue);
        crypto.secureZeroMemory(secret);
        expect(secret.every((b) => b == 0), isTrue);

        // Exercise default zeroize helper.
        final extra = Uint8List.fromList(const <int>[1, 2, 3, 4]);
        _DefaultZeroizeCrypto().callBaseZeroize(extra);
        expect(extra.every((b) => b == 0), isTrue);

        // VolumeKeyMaterial.dispose()
        final keys = PhantomKeyDerivation.deriveVolumeKeys(
          passphrase: 'zeroize-me',
          domainTag: PhantomConstants.tier0DomainTag,
          crypto: crypto,
          params: const KdfParams.fastForTesting(),
        );
        expect(keys.isDisposed, isFalse);
        expect(keys.encryptionKey.any((b) => b != 0), isTrue);
        expect(keys.permutationKey.any((b) => b != 0), isTrue);
        expect(keys.volumeEpoch.any((b) => b != 0), isTrue);

        keys.dispose();
        expect(keys.isDisposed, isTrue);
        expect(keys.encryptionKey.every((b) => b == 0), isTrue);
        expect(keys.permutationKey.every((b) => b == 0), isTrue);
        expect(keys.volumeEpoch.every((b) => b == 0), isTrue);
        // Idempotent second dispose call.
        keys.dispose();
        expect(keys.isDisposed, isTrue);

        // VolatileFileBuffer.dispose()
        const entry = VaultEntry(
          id: 'test-id',
          parentId: 'root',
          name: 'secret.txt',
          kind: VaultEntryKind.file,
          sizeBytes: 12,
          createdAtUtcMs: 1700000000000,
          modifiedAtUtcMs: 1700000000000,
          mimeType: 'text/plain',
          category: VaultFileCategory.documents,
        );
        final fileBuf = VolatileFileBuffer(
          entry: entry,
          bytes: Uint8List.fromList(utf8.encode('top-secret!!')),
        );
        expect(fileBuf.isDisposed, isFalse);
        expect(fileBuf.bytes.any((b) => b != 0), isTrue);
        fileBuf.dispose();
        expect(fileBuf.isDisposed, isTrue);
        expect(fileBuf.bytes.every((b) => b == 0), isTrue);
        // Idempotent second dispose call.
        fileBuf.dispose();
        expect(fileBuf.isDisposed, isTrue);

        // Exception string formatting.
        expect(
          const PhantomAuthException('bad tag').toString(),
          contains('PhantomAuthException: bad tag'),
        );
        expect(
          const KdfParams().memoryKiB,
          PhantomConstants.defaultArgon2MemoryKiB,
        );
      },
    );
  });
}
