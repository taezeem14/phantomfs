import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phantomfs/core/core.dart';
import 'package:phantomfs/crypto/pure_dart_crypto.dart';

void main() {
  late DartCryptoEngine crypto;

  setUp(() {
    crypto = DartCryptoEngine();
  });

  group('Shannon Entropy & Chi-Square Uniformity Verification', () {
    test(
      'fresh 256-sector (1 MiB) CSPRNG container meets deniability thresholds',
      () {
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 256,
          crypto: crypto,
        );

        final report = EntropyAnalyzer.analyze(device.rawBytes);
        expect(report.sampleByteCount, 256 * PhantomConstants.sectorSize);
        expect(report.histogram.length, 256);
        expect(report.minByteCount, greaterThan(0));
        expect(report.maxByteCount, greaterThanOrEqualTo(report.minByteCount));
        expect(report.shannonBitsPerByte, greaterThanOrEqualTo(7.99));
        expect(report.passesDeniabilityThreshold, isTrue);
        expect(report.chiSquareStatistic, lessThan(350.0));
      },
    );

    test(
      'container populated with highly compressible all-zero and repeated-byte files across Tier 0 & Tier 1 remains indistinguishable from CSPRNG noise',
      () {
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 256,
          crypto: crypto,
        );
        const fastKdf = KdfParams.fastForTesting();

        MultiTierVaultManager.initializeMultiTierContainer(
          device: device,
          crypto: crypto,
          decoyPassphrase: 'entropy-decoy-pass',
          hiddenPassphrase: 'entropy-hidden-pass',
          kdfParams: fastKdf,
          seedDecoy: (decoy) {
            // 128 KiB all-zero file + 64 KiB repeated 0x41 ('A') file.
            decoy.writeFile(
              name: 'zeros_decoy.bin',
              plaintextBytes: Uint8List(128 * 1024),
            );
            decoy.writeFile(
              name: 'repeated_a.bin',
              plaintextBytes: Uint8List.fromList(
                List<int>.filled(64 * 1024, 0x41),
              ),
            );
          },
          seedHidden: (hidden) {
            // 128 KiB all-0xFF file + 64 KiB alternating 0x00/0xFF file.
            hidden.writeFile(
              name: 'ones_hidden.bin',
              plaintextBytes: Uint8List.fromList(
                List<int>.filled(128 * 1024, 0xFF),
              ),
            );
            hidden.writeFile(
              name: 'striped_hidden.bin',
              plaintextBytes: Uint8List.fromList(
                List<int>.generate(64 * 1024, (i) => i.isEven ? 0x00 : 0xFF),
              ),
            );
          },
        );

        final report = EntropyAnalyzer.analyze(device.rawBytes);
        expect(report.shannonBitsPerByte, greaterThanOrEqualTo(7.99));
        expect(report.passesDeniabilityThreshold, isTrue);
        expect(report.chiSquareStatistic, lessThan(350.0));
      },
    );

    test('low-entropy control buffer, empty buffer, and normalizeBuckets', () {
      final zeros = Uint8List(65536);
      final zeroReport = EntropyAnalyzer.analyze(zeros);
      expect(zeroReport.shannonBitsPerByte, 0.0);
      expect(zeroReport.passesDeniabilityThreshold, isFalse);
      expect(zeroReport.minByteCount, 0);
      expect(zeroReport.maxByteCount, 65536);
      expect(zeroReport.chiSquareStatistic, greaterThan(100000.0));

      final zeroBuckets = EntropyAnalyzer.normalizeBuckets(
        zeroReport,
        bucketCount: 32,
      );
      expect(zeroBuckets.length, 32);
      expect(zeroBuckets.first, 1.0);
      expect(zeroBuckets.skip(1).every((v) => v == 0.0), isTrue);

      // Empty buffer edge case.
      final emptyReport = EntropyAnalyzer.analyze(Uint8List(0));
      expect(emptyReport.sampleByteCount, 0);
      expect(emptyReport.shannonBitsPerByte, 0.0);
      expect(emptyReport.chiSquareStatistic, 0.0);
      expect(emptyReport.passesDeniabilityThreshold, isFalse);

      final emptyBuckets = EntropyAnalyzer.normalizeBuckets(
        emptyReport,
        bucketCount: 16,
      );
      expect(emptyBuckets.length, 16);
      expect(emptyBuckets.every((v) => v == 0.0), isTrue);

      expect(
        () => EntropyAnalyzer.normalizeBuckets(emptyReport, bucketCount: 0),
        throwsArgumentError,
      );

      // Uniformly distributed buffer produces near-flat buckets.
      final uniform = Uint8List.fromList(
        List<int>.generate(256 * 64, (i) => i & 0xFF),
      );
      final uniformReport = EntropyAnalyzer.analyze(uniform);
      expect(uniformReport.shannonBitsPerByte, closeTo(8.0, 1e-12));
      expect(uniformReport.chiSquareStatistic, closeTo(0.0, 1e-12));
      final uniformBuckets = EntropyAnalyzer.normalizeBuckets(
        uniformReport,
        bucketCount: 32,
      );
      expect(uniformBuckets.every((v) => (v - 1.0).abs() < 1e-9), isTrue);
    });
  });

  group('Deterministic Fuzz Suite (10,000+ Malformed Sectors & 200+ Containers)', () {
    test(
      '10,000 malformed sectors achieve 100% rejection via PhantomAuthException with zero false accepts',
      () {
        final prng = Random(0x5048414E); // Deterministic seed ("PHAN")
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 64,
          crypto: crypto,
        );
        final keys = PhantomKeyDerivation.deriveVolumeKeys(
          passphrase: 'fuzz-sector-master-key',
          domainTag: PhantomConstants.tier0DomainTag,
          crypto: crypto,
          params: const KdfParams.fastForTesting(),
        );
        addTearDown(keys.dispose);

        final mapper = FeistelSectorMapper(
          permutationKey: keys.permutationKey,
          totalSectors: device.totalSectors,
          crypto: crypto,
        );
        final store = EncryptedSectorStore(
          device: device,
          mapper: mapper,
          keys: keys,
          crypto: crypto,
        );

        // Produce a valid reference ciphertext sector at logical block 1, gen 1.
        const targetLogical = 1;
        final validPayload = Uint8List.fromList(
          List<int>.generate(
            PhantomConstants.sectorPayloadBytes,
            (i) => (i * 7 + 3) & 0xFF,
          ),
        );
        store.writeLogicalBlock(
          targetLogical,
          validPayload,
          writeGeneration: 1,
        );
        final targetPhysical = mapper.logicalToPhysical(targetLogical);
        final validSector = device.readSector(targetPhysical);

        // Pre-allocate reusable buffers to keep 10,000 iterations fast.
        final scratch = Uint8List(PhantomConstants.sectorSize);
        final zeroSector = Uint8List(PhantomConstants.sectorSize);
        final onesSector = Uint8List.fromList(
          List<int>.filled(PhantomConstants.sectorSize, 0xFF),
        );
        // Swapped tag & leading ciphertext bytes.
        final swappedTagBody = Uint8List.fromList(validSector);
        for (var i = 0; i < 16; i++) {
          final tmp = swappedTagBody[i];
          swappedTagBody[i] = swappedTagBody[16 + i];
          swappedTagBody[16 + i] = tmp;
        }

        const totalIterations = 10000;
        var authRejections = 0;
        var falseAccepts = 0;

        for (var iter = 0; iter < totalIterations; iter++) {
          var readGen = 1;
          final mode = iter % 6;

          switch (mode) {
            case 0:
              // Fully random malformed sector (mutating 32-bit words quickly).
              final view = ByteData.sublistView(scratch);
              for (var off = 0; off < PhantomConstants.sectorSize; off += 4) {
                view.setUint32(off, prng.nextInt(0x100000000), Endian.little);
              }
              device.writeSector(targetPhysical, scratch);
            case 1:
              // Single random bit flip in valid sector (tag or ciphertext).
              scratch.setRange(0, PhantomConstants.sectorSize, validSector);
              final bytePos = prng.nextInt(PhantomConstants.sectorSize);
              final bitMask = 1 << prng.nextInt(8);
              scratch[bytePos] ^= bitMask;
              device.writeSector(targetPhysical, scratch);
            case 2:
              // All-zero sector with varied generation.
              device.writeSector(targetPhysical, zeroSector);
              readGen = (iter % 17) + 1;
            case 3:
              // All-0xFF sector with varied generation.
              device.writeSector(targetPhysical, onesSector);
              readGen = (iter % 19) + 1;
            case 4:
              // Swapped tag/body sector with random mutation.
              scratch.setRange(0, PhantomConstants.sectorSize, swappedTagBody);
              scratch[iter % PhantomConstants.sectorSize] ^=
                  (iter & 0xFE) | 0x01;
              device.writeSector(targetPhysical, scratch);
            case 5:
              // Replay valid sector under wrong writeGeneration (2..10000).
              device.writeSector(targetPhysical, validSector);
              readGen = 2 + (iter % 9999);
          }

          try {
            store.readLogicalBlock(targetLogical, writeGeneration: readGen);
            falseAccepts++;
          } on PhantomAuthException {
            authRejections++;
          }
        }

        expect(falseAccepts, 0);
        expect(authRejections, totalIterations);
      },
    );

    test(
      '220+ malformed-container fuzz attempts against PhantomVolume.mountVolume reject cleanly with PhantomAuthException',
      () {
        final prng = Random(0xF022C0DE);
        // Ultra-fast minimal Argon2id params (m=8 KiB, p=1, t=1) for container fuzzing.
        const fuzzKdf = KdfParams(memoryKiB: 8, parallelism: 1, iterations: 1);

        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 64,
          crypto: crypto,
        );
        final vol = PhantomVolume.formatVolume(
          device: device,
          crypto: crypto,
          passphrase: 'mount-fuzz-passphrase',
          tier: VolumeTier.decoy,
          kdfParams: fuzzKdf,
        );
        final rootPhys = vol.rootPhysicalSector;
        vol.dismount();

        final validRootSector = device.readSector(rootPhys);
        final scratch = Uint8List(PhantomConstants.sectorSize);

        const attempts = 220;
        var rejected = 0;

        for (var i = 0; i < attempts; i++) {
          final mode = i % 5;
          switch (mode) {
            case 0:
              // Flip a random bit in the encrypted root superblock.
              scratch.setRange(0, PhantomConstants.sectorSize, validRootSector);
              scratch[prng.nextInt(PhantomConstants.sectorSize)] ^=
                  1 << prng.nextInt(8);
              device.writeSector(rootPhys, scratch);
            case 1:
              // Fill root superblock with random noise.
              for (var b = 0; b < PhantomConstants.sectorSize; b++) {
                scratch[b] = prng.nextInt(256);
              }
              device.writeSector(rootPhys, scratch);
            case 2:
              // Fill root superblock with zeros or 0xFF.
              scratch.fillRange(
                0,
                PhantomConstants.sectorSize,
                i.isEven ? 0x00 : 0xFF,
              );
              device.writeSector(rootPhys, scratch);
            case 3:
              // Copy another random physical sector into root superblock slot.
              var otherPhys = prng.nextInt(device.totalSectors);
              if (otherPhys == rootPhys) {
                otherPhys = (otherPhys + 1) % device.totalSectors;
              }
              device.writeSector(rootPhys, device.readSector(otherPhys));
            case 4:
              // Restore valid root sector, but mount with wrong passphrase.
              device.writeSector(rootPhys, validRootSector);
          }

          final passphraseToTry = mode == 4
              ? 'wrong-fuzz-pass-$i'
              : 'mount-fuzz-passphrase';

          expect(
            () => PhantomVolume.mountVolume(
              device: device,
              crypto: crypto,
              passphrase: passphraseToTry,
              tier: VolumeTier.decoy,
              kdfParams: fuzzKdf,
            ),
            throwsA(isA<PhantomAuthException>()),
            reason:
                'Malformed container attempt $i (mode=$mode) was not rejected',
          );
          rejected++;
        }

        expect(rejected, attempts);

        // Restoring valid root sector still mounts cleanly.
        device.writeSector(rootPhys, validRootSector);
        final recovered = PhantomVolume.mountVolume(
          device: device,
          crypto: crypto,
          passphrase: 'mount-fuzz-passphrase',
          tier: VolumeTier.decoy,
          kdfParams: fuzzKdf,
        );
        expect(recovered.isMounted, isTrue);
        recovered.dismount();
      },
    );
  });
}
