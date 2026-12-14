import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phantomfs/core/core.dart';
import 'package:phantomfs/crypto/pure_dart_crypto.dart';

void main() {
  late DartCryptoEngine crypto;
  late Uint8List permKey;

  setUp(() {
    crypto = DartCryptoEngine();
    permKey = Uint8List.fromList(
      List<int>.generate(PhantomConstants.keyBytes, (i) => (i * 19 + 7) & 0xFF),
    );
  });

  group('4-Round Balanced Feistel Sector Dispersion', () {
    for (final totalSectors in const <int>[
      64,
      100,
      255,
      257,
      512,
      1000,
      2048,
    ]) {
      test('exhaustive bijectivity & exact inversion for N = $totalSectors', () {
        final mapper = FeistelSectorMapper(
          permutationKey: permKey,
          totalSectors: totalSectors,
          crypto: crypto,
        );

        final seenPhysical = <int>{};
        for (var logical = 0; logical < totalSectors; logical++) {
          final physical = mapper.logicalToPhysical(logical);
          expect(physical, inInclusiveRange(0, totalSectors - 1));
          expect(
            seenPhysical.add(physical),
            isTrue,
            reason:
                'Collision at logical=$logical -> physical=$physical for N=$totalSectors',
          );
          expect(
            mapper.physicalToLogical(physical),
            logical,
            reason:
                'Inverse mismatch for logical=$logical, physical=$physical, N=$totalSectors',
          );
        }

        expect(seenPhysical.length, totalSectors);
        expect(mapper.rootSuperblockSector, mapper.logicalToPhysical(0));
      });
    }

    test('sequential dispersion breaks contiguity for blocks 0..31', () {
      final mapper = FeistelSectorMapper(
        permutationKey: permKey,
        totalSectors: 1024,
        crypto: crypto,
      );

      final physicals = List<int>.generate(32, mapper.logicalToPhysical);
      var contiguousPairs = 0;
      for (var i = 1; i < physicals.length; i++) {
        if ((physicals[i] - physicals[i - 1]).abs() == 1) {
          contiguousPairs++;
        }
      }

      // Uniform dispersion across 1024 sectors should have ~0 contiguous pairs.
      expect(contiguousPairs, lessThan(3));

      // Verify wide spread across the container range.
      final minPhys = physicals.reduce((a, b) => a < b ? a : b);
      final maxPhys = physicals.reduce((a, b) => a > b ? a : b);
      expect(maxPhys - minPhys, greaterThan(512));
    });

    test('single-bit key sensitivity produces distinct permutations', () {
      final altKey = Uint8List.fromList(permKey);
      altKey[15] ^= 0x01;

      final mapperA = FeistelSectorMapper(
        permutationKey: permKey,
        totalSectors: 512,
        crypto: crypto,
      );
      final mapperB = FeistelSectorMapper(
        permutationKey: altKey,
        totalSectors: 512,
        crypto: crypto,
      );

      var differences = 0;
      for (var i = 0; i < 64; i++) {
        if (mapperA.logicalToPhysical(i) != mapperB.logicalToPhysical(i)) {
          differences++;
        }
      }
      expect(differences, greaterThan(55));
    });

    test('constructor validation and range bounds error checks', () {
      expect(
        () => FeistelSectorMapper(
          permutationKey: Uint8List(16),
          totalSectors: 64,
          crypto: crypto,
        ),
        throwsArgumentError,
      );
      expect(
        () => FeistelSectorMapper(
          permutationKey: permKey,
          totalSectors: 1,
          crypto: crypto,
        ),
        throwsArgumentError,
      );

      final mapper = FeistelSectorMapper(
        permutationKey: permKey,
        totalSectors: 64,
        crypto: crypto,
      );
      expect(() => mapper.logicalToPhysical(-1), throwsRangeError);
      expect(() => mapper.logicalToPhysical(64), throwsRangeError);
      expect(() => mapper.physicalToLogical(-1), throwsRangeError);
      expect(() => mapper.physicalToLogical(64), throwsRangeError);
    });
  });

  group('AEAD Sector Tamper, Replay & Key Lifecycle Verification', () {
    late MemoryBlockDevice device;
    late VolumeKeyMaterial keys;
    late FeistelSectorMapper mapper;
    late EncryptedSectorStore store;

    setUp(() {
      device = MemoryBlockDevice.initializeCsprng(
        totalSectors: 64,
        crypto: crypto,
      );
      keys = PhantomKeyDerivation.deriveVolumeKeys(
        passphrase: 'tamper-test-passphrase',
        domainTag: PhantomConstants.tier0DomainTag,
        crypto: crypto,
        params: const KdfParams.fastForTesting(),
      );
      mapper = FeistelSectorMapper(
        permutationKey: keys.permutationKey,
        totalSectors: device.totalSectors,
        crypto: crypto,
      );
      store = EncryptedSectorStore(
        device: device,
        mapper: mapper,
        keys: keys,
        crypto: crypto,
      );
    });

    tearDown(() {
      keys.dispose();
    });

    test(
      'single-bit tamper across tag bytes and ciphertext bytes ALWAYS throws PhantomAuthException',
      () {
        final payload = Uint8List.fromList(
          List<int>.generate(
            PhantomConstants.sectorPayloadBytes,
            (i) => (i * 13) & 0xFF,
          ),
        );
        store.writeLogicalBlock(5, payload, writeGeneration: 1);

        // Baseline valid read succeeds.
        final baseline = store.readLogicalBlock(5, writeGeneration: 1);
        expect(baseline, equals(payload));

        final physical = mapper.logicalToPhysical(5);
        final originalSector = device.readSector(physical);

        // Test every single bit of the 16-byte Poly1305 tag (128 bits).
        for (
          var byteIdx = 0;
          byteIdx < PhantomConstants.authTagBytes;
          byteIdx++
        ) {
          for (var bit = 0; bit < 8; bit++) {
            final tampered = Uint8List.fromList(originalSector);
            tampered[byteIdx] ^= (1 << bit);
            device.writeSector(physical, tampered);

            expect(
              () => store.readLogicalBlock(5, writeGeneration: 1),
              throwsA(isA<PhantomAuthException>()),
              reason: 'Failed to detect tag flip at byte=$byteIdx bit=$bit',
            );
          }
        }

        // Test bit flips distributed across all ciphertext regions including
        // first, middle, and final bytes of the 4080-byte ciphertext.
        final sampledCipherOffsets = <int>[
          PhantomConstants.authTagBytes,
          PhantomConstants.authTagBytes + 1,
          PhantomConstants.authTagBytes + 15,
          PhantomConstants.authTagBytes + 16,
          PhantomConstants.authTagBytes + 63,
          PhantomConstants.authTagBytes + 64,
          PhantomConstants.authTagBytes + 512,
          PhantomConstants.authTagBytes + 1024,
          PhantomConstants.authTagBytes + 2048,
          PhantomConstants.authTagBytes + 3072,
          PhantomConstants.sectorSize - 2,
          PhantomConstants.sectorSize - 1,
        ];
        for (final offset in sampledCipherOffsets) {
          for (var bit = 0; bit < 8; bit++) {
            final tampered = Uint8List.fromList(originalSector);
            tampered[offset] ^= (1 << bit);
            device.writeSector(physical, tampered);

            expect(
              () => store.readLogicalBlock(5, writeGeneration: 1),
              throwsA(isA<PhantomAuthException>()),
              reason:
                  'Failed to detect ciphertext flip at offset=$offset bit=$bit',
            );
          }
        }

        // Restoring original sector restores authentication.
        device.writeSector(physical, originalSector);
        expect(store.readLogicalBlock(5, writeGeneration: 1), equals(payload));
      },
    );

    test(
      'cross-sector block-swap and generation-replay attacks throw PhantomAuthException',
      () {
        final payloadA = Uint8List.fromList(List<int>.filled(256, 0xAA));
        final payloadB = Uint8List.fromList(List<int>.filled(256, 0xBB));

        store.writeLogicalBlock(3, payloadA, writeGeneration: 1);
        store.writeLogicalBlock(7, payloadB, writeGeneration: 1);

        final phys3 = mapper.logicalToPhysical(3);
        final phys7 = mapper.logicalToPhysical(7);
        final cipher3 = device.readSector(phys3);
        final cipher7 = device.readSector(phys7);

        // Swap valid encrypted sectors between logical block 3 and 7.
        device.writeSector(phys3, cipher7);
        device.writeSector(phys7, cipher3);

        expect(
          () => store.readLogicalBlock(3, writeGeneration: 1),
          throwsA(isA<PhantomAuthException>()),
        );
        expect(
          () => store.readLogicalBlock(7, writeGeneration: 1),
          throwsA(isA<PhantomAuthException>()),
        );

        // Restore block 3, then test generation mismatch (AAD + nonce binding).
        device.writeSector(phys3, cipher3);
        expect(
          () => store.readLogicalBlock(3, writeGeneration: 2),
          throwsA(isA<PhantomAuthException>()),
        );
        expect(
          () => store.readLogicalBlock(3, writeGeneration: 0),
          throwsA(isA<PhantomAuthException>()),
        );

        // Short payload padding round-trip preserves prefix bytes.
        final readBack = store.readLogicalBlock(3, writeGeneration: 1);
        expect(readBack.sublist(0, payloadA.length), equals(payloadA));

        // Wipe logical block to noise invalidates previous tag.
        store.wipeLogicalBlockToNoise(3);
        expect(
          () => store.readLogicalBlock(3, writeGeneration: 1),
          throwsA(isA<PhantomAuthException>()),
        );
      },
    );

    test(
      'oversized payload and disposed key material throw expected errors',
      () {
        expect(
          () => store.writeLogicalBlock(
            1,
            Uint8List(PhantomConstants.sectorPayloadBytes + 1),
            writeGeneration: 1,
          ),
          throwsArgumentError,
        );

        keys.dispose();
        expect(
          () => store.writeLogicalBlock(1, Uint8List(32), writeGeneration: 1),
          throwsStateError,
        );
        expect(
          () => store.readLogicalBlock(1, writeGeneration: 1),
          throwsStateError,
        );
      },
    );

    test('MemoryBlockDevice bounds & constructor validation', () {
      expect(
        () =>
            MemoryBlockDevice.initializeCsprng(totalSectors: 1, crypto: crypto),
        throwsArgumentError,
      );
      expect(
        () => MemoryBlockDevice.fromBytes(Uint8List(0)),
        throwsArgumentError,
      );
      expect(
        () => MemoryBlockDevice.fromBytes(Uint8List(100)),
        throwsArgumentError,
      );

      final wrapped = MemoryBlockDevice.fromBytes(
        Uint8List(PhantomConstants.sectorSize * 4),
      );
      expect(wrapped.totalSectors, 4);
      expect(wrapped.sectorSize, PhantomConstants.sectorSize);
      expect(wrapped.rawBytes.length, PhantomConstants.sectorSize * 4);
      expect(() => wrapped.readSector(-1), throwsRangeError);
      expect(() => wrapped.readSector(4), throwsRangeError);
      expect(() => wrapped.writeSector(-1, Uint8List(4096)), throwsRangeError);
      expect(() => wrapped.writeSector(0, Uint8List(10)), throwsArgumentError);
      expect(wrapped.readRawSample(maxBytes: 0), isEmpty);
      expect(wrapped.readRawSample(maxBytes: 128).length, 128);
      expect(
        wrapped.readRawSample(maxBytes: 999999).length,
        PhantomConstants.sectorSize * 4,
      );
      wrapped.flush();
    });
  });
}
