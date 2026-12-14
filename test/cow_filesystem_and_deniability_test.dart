import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:phantomfs/core/core.dart';
import 'package:phantomfs/crypto/pure_dart_crypto.dart';
import 'package:phantomfs/data/file_block_device.dart';

bool _containsAsciiSubstring(Uint8List haystack, String needle) {
  final needleBytes = utf8.encode(needle);
  if (needleBytes.isEmpty || needleBytes.length > haystack.length) {
    return false;
  }
  outer:
  for (var i = 0; i <= haystack.length - needleBytes.length; i++) {
    for (var j = 0; j < needleBytes.length; j++) {
      if (haystack[i + j] != needleBytes[j]) {
        continue outer;
      }
    }
    return true;
  }
  return false;
}

void main() {
  late DartCryptoEngine crypto;
  const fastKdf = KdfParams.fastForTesting();

  setUp(() {
    crypto = DartCryptoEngine();
  });

  group('CoW Encrypted Mini-Filesystem Lifecycle', () {
    test(
      'format, mount, nested directories, single/multi-sector files, CoW overwrite, read/zeroize, search/category, and recursive delete',
      () {
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 128,
          crypto: crypto,
        );

        final vol = PhantomVolume.formatVolume(
          device: device,
          crypto: crypto,
          passphrase: 'cow-master-passphrase',
          tier: VolumeTier.decoy,
          kdfParams: fastKdf,
        );

        expect(vol.isMounted, isTrue);
        expect(vol.tier, VolumeTier.decoy);
        expect(vol.domainTag, PhantomConstants.tier0DomainTag);
        expect(vol.totalSectors, 128);
        expect(vol.volumeGeneration, 1);
        expect(vol.readOnlyGuard, isFalse);
        expect(vol.usedSectorCount, 1);
        expect(vol.getEntry('non-existent'), isNull);

        // Create nested directories.
        final docsDir = vol.createDirectory(name: 'Documents');
        final nestedDir = vol.createDirectory(
          name: 'Tax2026',
          parentId: docsDir.id,
        );
        expect(docsDir.isDirectory, isTrue);
        expect(docsDir.isFile, isFalse);
        expect(docsDir.createdAt.isUtc, isTrue);
        expect(docsDir.modifiedAt.isUtc, isTrue);

        // Duplicate / empty / invalid parent errors.
        expect(
          () => vol.createDirectory(name: '   '),
          throwsA(isA<PhantomVolumeException>()),
        );
        expect(
          () => vol.createDirectory(name: 'Documents'),
          throwsA(isA<PhantomVolumeException>()),
        );
        expect(
          () => vol.createDirectory(name: 'Bad', parentId: 'missing-parent'),
          throwsA(isA<PhantomVolumeException>()),
        );

        // Single-sector file + empty file + multi-sector (>16 KiB = 5 sectors) file.
        final noteBytes = Uint8List.fromList(
          utf8.encode('Confidential meeting notes for Q4 roadmap.'),
        );
        final noteEntry = vol.writeFile(
          name: 'notes.md',
          plaintextBytes: noteBytes,
          parentId: docsDir.id,
        );
        expect(noteEntry.isFile, isTrue);
        expect(noteEntry.sizeBytes, noteBytes.length);
        expect(noteEntry.mimeType, 'text/markdown');
        expect(noteEntry.category, VaultFileCategory.documents);
        expect(noteEntry.logicalBlocks.length, 1);

        final emptyEntry = vol.writeFile(
          name: 'empty.txt',
          plaintextBytes: Uint8List(0),
        );
        expect(emptyEntry.sizeBytes, 0);
        expect(emptyEntry.logicalBlocks, isEmpty);

        final largeBytes = Uint8List.fromList(
          List<int>.generate(20 * 1024 + 137, (i) => (i * 29 + 11) & 0xFF),
        );
        final largeEntry = vol.writeFile(
          name: 'backup_bundle.zip',
          plaintextBytes: largeBytes,
          parentId: nestedDir.id,
        );
        expect(largeEntry.logicalBlocks.length, 6);
        expect(largeEntry.mimeType, 'application/zip');
        expect(largeEntry.category, VaultFileCategory.archives);

        // Exercise MIME & category inference across file types.
        final srcEntry = vol.writeFile(
          name: 'cipher.dart',
          plaintextBytes: Uint8List.fromList(utf8.encode('void main() {}')),
        );
        expect(srcEntry.category, VaultFileCategory.source);
        expect(srcEntry.mimeType, 'text/x-source');

        final imgEntry = vol.writeFile(
          name: 'diagram.png',
          plaintextBytes: Uint8List.fromList(const <int>[137, 80, 78, 71]),
        );
        expect(imgEntry.category, VaultFileCategory.projects);
        expect(imgEntry.mimeType, 'image/png');

        // Exercise remaining MIME extensions & no-extension fallback.
        for (final fname in const <String>[
          'a.json',
          'b.yaml',
          'c.pdf',
          'd.jpg',
          'e.webp',
          'f.gif',
          'g.svg',
          'h.gz',
          'i.tar',
          'j.csv',
          'k.html',
          'README',
          'unknown.xyz',
        ]) {
          vol.writeFile(
            name: fname,
            plaintextBytes: Uint8List.fromList(utf8.encode('x')),
            parentId: nestedDir.id,
          );
        }

        // Write validation errors.
        expect(
          () => vol.writeFile(name: '  ', plaintextBytes: Uint8List(1)),
          throwsA(isA<PhantomVolumeException>()),
        );
        expect(
          () => vol.writeFile(name: 'Documents', plaintextBytes: Uint8List(1)),
          throwsA(isA<PhantomVolumeException>()),
        );

        // CoW overwrite existing file: verify generation increment, new blocks
        // allocated, and old physical sector wiped to fresh noise!
        final keysForInspect = PhantomKeyDerivation.deriveVolumeKeys(
          passphrase: 'cow-master-passphrase',
          domainTag: PhantomConstants.tier0DomainTag,
          crypto: crypto,
          params: fastKdf,
        );
        final inspectMapper = FeistelSectorMapper(
          permutationKey: keysForInspect.permutationKey,
          totalSectors: device.totalSectors,
          crypto: crypto,
        );
        addTearDown(keysForInspect.dispose);

        final oldNoteLogical = noteEntry.logicalBlocks.single;
        final oldNotePhysical = inspectMapper.logicalToPhysical(oldNoteLogical);
        final oldNoteRawSector = device.readSector(oldNotePhysical);
        final genBeforeOverwrite = vol.volumeGeneration;

        final updatedNoteBytes = Uint8List.fromList(
          utf8.encode('Updated Q4 roadmap after security review!'),
        );
        final overwritten = vol.writeFile(
          name: 'notes.md',
          plaintextBytes: updatedNoteBytes,
          parentId: docsDir.id,
        );
        expect(overwritten.id, noteEntry.id);
        expect(vol.volumeGeneration, genBeforeOverwrite + 1);
        expect(overwritten.logicalBlocks.single, isNot(oldNoteLogical));
        // Old sector must be wiped to fresh noise (bytes changed).
        expect(
          device.readSector(oldNotePhysical),
          isNot(equals(oldNoteRawSector)),
        );

        // Read to VolatileFileBuffer and verify exact payload + zeroization on dispose.
        final readLarge = vol.readFileToMemory(largeEntry.id);
        expect(readLarge.bytes, equals(largeBytes));
        expect(readLarge.isDisposed, isFalse);
        readLarge.dispose();
        expect(readLarge.isDisposed, isTrue);
        expect(readLarge.bytes.every((b) => b == 0), isTrue);

        final readNote = vol.readFileToMemory(overwritten.id);
        expect(readNote.bytes, equals(updatedNoteBytes));
        readNote.dispose();

        // Reading directory or missing ID throws PhantomVolumeException.
        expect(
          () => vol.readFileToMemory(docsDir.id),
          throwsA(isA<PhantomVolumeException>()),
        );
        expect(
          () => vol.readFileToMemory('missing-id'),
          throwsA(isA<PhantomVolumeException>()),
        );

        // Search & category filtering + directory-first sorting.
        final rootList = vol.listEntries();
        expect(rootList.first.isDirectory, isTrue);
        expect(rootList.first.name, 'Documents');

        final searchGlobal = vol.listEntries(searchQuery: 'BACKUP');
        expect(
          searchGlobal.map((e) => e.name),
          equals(<String>['backup_bundle.zip']),
        );

        final searchScoped = vol.listEntries(
          parentId: docsDir.id,
          searchQuery: 'notes',
        );
        expect(searchScoped.length, 1);

        final searchScopedMiss = vol.listEntries(
          parentId: docsDir.id,
          searchQuery: 'backup_bundle',
        );
        expect(searchScopedMiss, isEmpty);

        final sourceOnly = vol.listEntries(category: VaultFileCategory.source);
        expect(sourceOnly.map((e) => e.name), equals(<String>['cipher.dart']));

        // Delete a single file and recursively delete Documents directory.
        vol.deleteEntry(emptyEntry.id);
        expect(vol.getEntry(emptyEntry.id), isNull);

        final freedPhysical = inspectMapper.logicalToPhysical(
          largeEntry.logicalBlocks.first,
        );
        final rawBeforeDelete = device.readSector(freedPhysical);

        vol.deleteEntry(docsDir.id);
        expect(vol.getEntry(docsDir.id), isNull);
        expect(vol.getEntry(nestedDir.id), isNull);
        expect(vol.getEntry(largeEntry.id), isNull);
        expect(vol.getEntry(overwritten.id), isNull);
        expect(
          device.readSector(freedPhysical),
          isNot(equals(rawBeforeDelete)),
        );

        expect(
          () => vol.deleteEntry('does-not-exist'),
          throwsA(isA<PhantomVolumeException>()),
        );

        // Dismount and remount to verify persistence.
        vol.dismount();
        expect(vol.isMounted, isFalse);
        vol.dismount(); // idempotent
        expect(() => vol.listEntries(), throwsA(isA<PhantomVolumeException>()));

        final remounted = PhantomVolume.mountVolume(
          device: device,
          crypto: crypto,
          passphrase: 'cow-master-passphrase',
          tier: VolumeTier.decoy,
          kdfParams: fastKdf,
        );
        addTearDown(remounted.dismount);

        final remainingNames = remounted
            .listEntries()
            .map((e) => e.name)
            .toList();
        expect(remainingNames, equals(<String>['cipher.dart', 'diagram.png']));
        final cipherBuf = remounted.readFileToMemory(srcEntry.id);
        expect(utf8.decode(cipherBuf.bytes), 'void main() {}');
        cipherBuf.dispose();
      },
    );

    test(
      'catalog overflow (>4080 bytes with 45+ files) spills cleanly into overflow blocks, remounts, and shrinks back',
      () {
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 256,
          crypto: crypto,
        );

        final vol = PhantomVolume.formatVolume(
          device: device,
          crypto: crypto,
          passphrase: 'overflow-passphrase',
          tier: VolumeTier.decoy,
          kdfParams: fastKdf,
        );

        final createdIds = <String, Uint8List>{};
        // Each VaultEntry JSON is ~240 bytes, so 48 entries > 11 KiB (~3 overflow sectors).
        for (var i = 0; i < 48; i++) {
          final payload = Uint8List.fromList(
            utf8.encode('payload-for-overflow-file-$i'),
          );
          final entry = vol.writeFile(
            name:
                'long_catalog_entry_document_number_${i.toString().padLeft(2, '0')}.txt',
            plaintextBytes: payload,
          );
          createdIds[entry.id] = payload;
        }

        // Total used sectors should exceed 1 (superblock) + 48 (files) because
        // overflow catalog blocks are allocated.
        expect(vol.usedSectorCount, greaterThan(49));
        vol.dismount();

        // Remount and verify EVERY single file and its exact bytes.
        final remounted = PhantomVolume.mountVolume(
          device: device,
          crypto: crypto,
          passphrase: 'overflow-passphrase',
          tier: VolumeTier.decoy,
          kdfParams: fastKdf,
        );

        expect(remounted.listEntries().length, 48);
        for (final kv in createdIds.entries) {
          final buf = remounted.readFileToMemory(kv.key);
          expect(buf.bytes, equals(kv.value));
          buf.dispose();
        }

        // Delete 46 files so the catalog shrinks back under 4076 bytes (clearing
        // and wiping overflow blocks back to inline root superblock).
        final allIds = createdIds.keys.toList();
        for (var i = 0; i < 46; i++) {
          remounted.deleteEntry(allIds[i]);
        }
        expect(remounted.listEntries().length, 2);
        // 1 superblock + 2 remaining file sectors = 3 sectors (0 overflow blocks).
        expect(remounted.usedSectorCount, 3);
        remounted.dismount();

        final remountedSmall = PhantomVolume.mountVolume(
          device: device,
          crypto: crypto,
          passphrase: 'overflow-passphrase',
          tier: VolumeTier.decoy,
          kdfParams: fastKdf,
        );
        expect(remountedSmall.listEntries().length, 2);
        remountedSmall.dismount();
      },
    );

    test(
      'container capacity exhaustion rolls back cleanly without corrupting superblock',
      () {
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 8,
          crypto: crypto,
        );

        final vol = PhantomVolume.formatVolume(
          device: device,
          crypto: crypto,
          passphrase: 'tiny-vault',
          tier: VolumeTier.decoy,
          kdfParams: fastKdf,
        );
        addTearDown(vol.dismount);

        final small = vol.writeFile(
          name: 'ok.txt',
          plaintextBytes: Uint8List.fromList(utf8.encode('fits')),
        );
        expect(small.logicalBlocks.length, 1);

        // Request 10 sectors when only 6 remain.
        expect(
          () => vol.writeFile(
            name: 'too_big.bin',
            plaintextBytes: Uint8List(10 * PhantomConstants.sectorPayloadBytes),
          ),
          throwsA(isA<PhantomVolumeException>()),
        );

        // Existing file remains intact.
        expect(vol.listEntries().length, 1);
        final buf = vol.readFileToMemory(small.id);
        expect(utf8.decode(buf.bytes), 'fits');
        buf.dispose();
      },
    );

    test(
      'root sector collision guard and superblock structural error handling',
      () {
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 64,
          crypto: crypto,
        );

        final keys = PhantomKeyDerivation.deriveVolumeKeys(
          passphrase: 'collide-pass',
          domainTag: PhantomConstants.tier0DomainTag,
          crypto: crypto,
          params: fastKdf,
        );
        final mapper = FeistelSectorMapper(
          permutationKey: keys.permutationKey,
          totalSectors: device.totalSectors,
          crypto: crypto,
        );
        final rootPhys = mapper.rootSuperblockSector;

        // Avoid set containing root superblock physical sector MUST throw.
        expect(
          () => PhantomVolume.formatVolume(
            device: device,
            crypto: crypto,
            passphrase: 'collide-pass',
            tier: VolumeTier.decoy,
            kdfParams: fastKdf,
            avoidPhysicalSectors: <int>{rootPhys},
          ),
          throwsA(isA<PhantomVolumeException>()),
        );

        // Manually craft malformed authenticated superblocks to test mount
        // structural validation paths.
        final store = EncryptedSectorStore(
          device: device,
          mapper: mapper,
          keys: keys,
          crypto: crypto,
        );

        Uint8List frameBytes(Uint8List payload) {
          final framed = Uint8List(4 + payload.length);
          ByteData.sublistView(
            framed,
            0,
            4,
          ).setUint32(0, payload.length, Endian.little);
          framed.setRange(4, framed.length, payload);
          return framed;
        }

        // 1) Invalid length prefix (0).
        store.writeLogicalBlock(0, Uint8List(16), writeGeneration: 0);
        expect(
          () => PhantomVolume.mountVolume(
            device: device,
            crypto: crypto,
            passphrase: 'collide-pass',
            tier: VolumeTier.decoy,
            kdfParams: fastKdf,
          ),
          throwsA(isA<PhantomAuthException>()),
        );

        // 2) Corrupt JSON bytes.
        store.writeLogicalBlock(
          0,
          frameBytes(Uint8List.fromList(utf8.encode('{not-valid-json'))),
          writeGeneration: 0,
        );
        expect(
          () => PhantomVolume.mountVolume(
            device: device,
            crypto: crypto,
            passphrase: 'collide-pass',
            tier: VolumeTier.decoy,
            kdfParams: fastKdf,
          ),
          throwsA(isA<PhantomAuthException>()),
        );

        // 3) Valid JSON array instead of map.
        store.writeLogicalBlock(
          0,
          frameBytes(Uint8List.fromList(utf8.encode('[1,2,3]'))),
          writeGeneration: 0,
        );
        expect(
          () => PhantomVolume.mountVolume(
            device: device,
            crypto: crypto,
            passphrase: 'collide-pass',
            tier: VolumeTier.decoy,
            kdfParams: fastKdf,
          ),
          throwsA(isA<PhantomAuthException>()),
        );

        // 4) Unsupported superblock version.
        store.writeLogicalBlock(
          0,
          frameBytes(
            Uint8List.fromList(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'version': 999,
                  'domainTag': PhantomConstants.tier0DomainTag,
                }),
              ),
            ),
          ),
          writeGeneration: 0,
        );
        expect(
          () => PhantomVolume.mountVolume(
            device: device,
            crypto: crypto,
            passphrase: 'collide-pass',
            tier: VolumeTier.decoy,
            kdfParams: fastKdf,
          ),
          throwsA(isA<PhantomAuthException>()),
        );

        // 5) Domain tag mismatch inside superblock.
        store.writeLogicalBlock(
          0,
          frameBytes(
            Uint8List.fromList(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'version': PhantomConstants.superblockVersion,
                  'domainTag': 'wrong-domain-tag',
                }),
              ),
            ),
          ),
          writeGeneration: 0,
        );
        expect(
          () => PhantomVolume.mountVolume(
            device: device,
            crypto: crypto,
            passphrase: 'collide-pass',
            tier: VolumeTier.decoy,
            kdfParams: fastKdf,
          ),
          throwsA(isA<PhantomAuthException>()),
        );

        // 6) Overflow block pointing to corrupt JSON.
        store.writeLogicalBlock(
          2,
          frameBytes(Uint8List.fromList(utf8.encode('not-json-overflow'))),
          writeGeneration: 1,
        );
        store.writeLogicalBlock(
          0,
          frameBytes(
            Uint8List.fromList(
              utf8.encode(
                jsonEncode(<String, Object?>{
                  'version': PhantomConstants.superblockVersion,
                  'domainTag': PhantomConstants.tier0DomainTag,
                  'tier': VolumeTier.decoy.name,
                  'overflowBlocks': <int>[2],
                  'overflowBlockGenerations': <String, int>{'2': 1},
                }),
              ),
            ),
          ),
          writeGeneration: 0,
        );
        expect(
          () => PhantomVolume.mountVolume(
            device: device,
            crypto: crypto,
            passphrase: 'collide-pass',
            tier: VolumeTier.decoy,
            kdfParams: fastKdf,
          ),
          throwsA(isA<PhantomAuthException>()),
        );

        // 7) Overflow block pointing to non-map JSON.
        store.writeLogicalBlock(
          2,
          frameBytes(Uint8List.fromList(utf8.encode('[42]'))),
          writeGeneration: 1,
        );
        expect(
          () => PhantomVolume.mountVolume(
            device: device,
            crypto: crypto,
            passphrase: 'collide-pass',
            tier: VolumeTier.decoy,
            kdfParams: fastKdf,
          ),
          throwsA(isA<PhantomAuthException>()),
        );

        keys.dispose();
        expect(
          const PhantomVolumeException('test').toString(),
          'PhantomVolumeException: test',
        );
      },
    );
  });

  group('Multi-Tier Plausible Deniability & Read-Only Guard', () {
    test(
      'Tier 0 (Decoy), Tier 1 (Hidden), and Duress coexist with zero plaintext markers and independent unlock',
      () {
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 128,
          crypto: crypto,
        );

        final result = MultiTierVaultManager.initializeMultiTierContainer(
          device: device,
          crypto: crypto,
          decoyPassphrase: 'decoy-pass-alpha',
          hiddenPassphrase: 'hidden-pass-omega',
          duressPassphrase: 'duress-pass-zero',
          kdfParams: fastKdf,
          enableDecoyReadOnlyGuard: true,
          seedDecoy: (decoy) {
            decoy.writeFile(
              name: 'vacation_itinerary.txt',
              plaintextBytes: Uint8List.fromList(
                utf8.encode('Day 1: Beach, Day 2: Museum'),
              ),
            );
          },
          seedHidden: (hidden) {
            hidden.writeFile(
              name: 'whistleblower_dossier.pdf',
              plaintextBytes: Uint8List.fromList(
                utf8.encode('SECRET-PAYLOAD-TIER1-EVIDENCE'),
              ),
            );
          },
          seedDuress: (duress) {
            duress.writeFile(
              name: 'grocery_list.txt',
              plaintextBytes: Uint8List.fromList(
                utf8.encode('Milk, Eggs, Bread'),
              ),
            );
          },
        );

        expect(result.hiddenRootSector, isNotNull);
        expect(result.duressRootSector, isNotNull);
        expect(
          <int>{
            result.decoyRootSector,
            result.hiddenRootSector!,
            result.duressRootSector!,
          }.length,
          3,
        );

        // Forensic scan of raw container bytes: ZERO magic bytes, ZERO
        // plaintext filenames, ZERO JSON keys, ZERO plaintext file contents!
        final raw = device.rawBytes;
        for (final forbidden in const <String>[
          'PHANTOM',
          'phantomfs',
          'vacation_itinerary.txt',
          'whistleblower_dossier.pdf',
          'grocery_list.txt',
          'SECRET-PAYLOAD-TIER1-EVIDENCE',
          'volumeGeneration',
          'domainTag',
          'readOnlyGuard',
          'overflowBlocks',
          'logicalBlocks',
          'Beach',
          'Museum',
        ]) {
          expect(
            _containsAsciiSubstring(raw, forbidden),
            isFalse,
            reason: 'Plaintext marker "$forbidden" leaked into raw container!',
          );
        }

        // Wrong passphrase returns null silently.
        final progressLog = <double>[];
        final wrongMount = MultiTierVaultManager.tryMount(
          device: device,
          crypto: crypto,
          passphrase: 'completely-wrong-passphrase',
          kdfParams: fastKdf,
          onProgress: (p, _) => progressLog.add(p),
        );
        expect(wrongMount, isNull);
        expect(progressLog, isNotEmpty);

        // Empty candidateTiers returns null.
        expect(
          MultiTierVaultManager.tryMount(
            device: device,
            crypto: crypto,
            passphrase: 'decoy-pass-alpha',
            candidateTiers: const <VolumeTier>[],
            kdfParams: fastKdf,
          ),
          isNull,
        );

        // Unlock Tier 0 (Decoy) -> Read-Only Guard active by default!
        final decoyMount = MultiTierVaultManager.tryMount(
          device: device,
          crypto: crypto,
          passphrase: 'decoy-pass-alpha',
          kdfParams: fastKdf,
        );
        expect(decoyMount, isNotNull);
        expect(decoyMount!.tier, VolumeTier.decoy);
        expect(decoyMount.readOnlyGuard, isTrue);
        expect(
          decoyMount.listEntries().map((e) => e.name),
          equals(<String>['vacation_itinerary.txt']),
        );

        // Read-Only Guard blocks writes & deletes until toggled off.
        expect(
          () => decoyMount.writeFile(
            name: 'blocked.txt',
            plaintextBytes: Uint8List.fromList(utf8.encode('blocked')),
          ),
          throwsA(isA<PhantomVolumeException>()),
        );
        expect(
          () => decoyMount.createDirectory(name: 'blocked_dir'),
          throwsA(isA<PhantomVolumeException>()),
        );
        expect(
          () => decoyMount.deleteEntry(decoyMount.listEntries().first.id),
          throwsA(isA<PhantomVolumeException>()),
        );

        // Explicitly disable Read-Only Guard -> writes now succeed and persist.
        decoyMount.setReadOnlyGuard(false);
        expect(decoyMount.readOnlyGuard, isFalse);
        decoyMount.writeFile(
          name: 'allowed_note.txt',
          plaintextBytes: Uint8List.fromList(utf8.encode('now writable')),
        );
        expect(decoyMount.listEntries().length, 2);
        decoyMount.dismount();

        // Unlock Tier 1 (Hidden) independently.
        final hiddenMount = MultiTierVaultManager.tryMount(
          device: device,
          crypto: crypto,
          passphrase: 'hidden-pass-omega',
          kdfParams: fastKdf,
        );
        expect(hiddenMount, isNotNull);
        expect(hiddenMount!.tier, VolumeTier.hidden);
        expect(hiddenMount.readOnlyGuard, isFalse);
        expect(
          hiddenMount.listEntries().map((e) => e.name),
          equals(<String>['whistleblower_dossier.pdf']),
        );
        final dossierBuf = hiddenMount.readFileToMemory(
          hiddenMount.listEntries().first.id,
        );
        expect(utf8.decode(dossierBuf.bytes), 'SECRET-PAYLOAD-TIER1-EVIDENCE');
        dossierBuf.dispose();
        hiddenMount.dismount();

        // Unlock Duress Tier independently.
        final duressMount = MultiTierVaultManager.tryMount(
          device: device,
          crypto: crypto,
          passphrase: 'duress-pass-zero',
          kdfParams: fastKdf,
        );
        expect(duressMount, isNotNull);
        expect(duressMount!.tier, VolumeTier.duress);
        expect(
          duressMount.listEntries().map((e) => e.name),
          equals(<String>['grocery_list.txt']),
        );
        duressMount.dismount();
      },
    );

    test(
      'custom domain tag format and tryMount works and rejects wrong key',
      () {
        final device = MemoryBlockDevice.initializeCsprng(
          totalSectors: 64,
          crypto: crypto,
        );

        final custom = PhantomVolume.formatVolume(
          device: device,
          crypto: crypto,
          passphrase: 'custom-secret',
          tier: VolumeTier.hidden,
          customDomainTag: 'org.phantom.custom-tier-9',
          kdfParams: fastKdf,
        );
        custom.writeFile(
          name: 'custom.txt',
          plaintextBytes: Uint8List.fromList(utf8.encode('custom-domain-data')),
        );
        custom.dismount();

        final mounted = MultiTierVaultManager.tryMount(
          device: device,
          crypto: crypto,
          passphrase: 'custom-secret',
          customDomainTag: 'org.phantom.custom-tier-9',
          kdfParams: fastKdf,
        );
        expect(mounted, isNotNull);
        expect(mounted!.domainTag, 'org.phantom.custom-tier-9');
        expect(mounted.listEntries().single.name, 'custom.txt');
        mounted.dismount();

        final failed = MultiTierVaultManager.tryMount(
          device: device,
          crypto: crypto,
          passphrase: 'wrong-secret',
          customDomainTag: 'org.phantom.custom-tier-9',
          kdfParams: fastKdf,
        );
        expect(failed, isNull);
      },
    );
  });

  group('FileBlockDevice Disk I/O Persistence & Model Coverage', () {
    test(
      'FileBlockDevice creates, persists across close/reopen, and cleans up',
      () {
        final tempDir = Directory.systemTemp.createTempSync('phantomfs_qa_');
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final containerPath =
            '${tempDir.path}${Platform.pathSeparator}nested${Platform.pathSeparator}vault.bin';

        // Invalid sector count rejected.
        expect(
          () => FileBlockDevice.openOrCreate(
            path: containerPath,
            totalSectors: 16,
            crypto: crypto,
          ),
          throwsArgumentError,
        );

        final device1 = FileBlockDevice.openOrCreate(
          path: containerPath,
          totalSectors: 64,
          crypto: crypto,
        );
        expect(device1.totalSectors, 64);
        expect(device1.sectorSize, PhantomConstants.sectorSize);
        expect(device1.isClosed, isFalse);
        expect(
          File(containerPath).lengthSync(),
          64 * PhantomConstants.sectorSize,
        );

        MultiTierVaultManager.initializeMultiTierContainer(
          device: device1,
          crypto: crypto,
          decoyPassphrase: 'disk-decoy-pass',
          hiddenPassphrase: 'disk-hidden-pass',
          kdfParams: fastKdf,
          seedDecoy: (v) {
            v.writeFile(
              name: 'readme.txt',
              plaintextBytes: Uint8List.fromList(
                utf8.encode('persisted decoy'),
              ),
            );
          },
          seedHidden: (v) {
            v.writeFile(
              name: 'keys.json',
              plaintextBytes: Uint8List.fromList(
                utf8.encode('{"secret":true}'),
              ),
            );
          },
        );

        final sample = device1.readRawSample(maxBytes: 16384);
        expect(sample.length, 16384);
        expect(device1.readRawSample(maxBytes: 0), isEmpty);

        // Bounds & size errors while open.
        expect(() => device1.readSector(-1), throwsRangeError);
        expect(() => device1.readSector(64), throwsRangeError);
        expect(
          () => device1.writeSector(0, Uint8List(10)),
          throwsArgumentError,
        );

        device1.close();
        device1.close(); // idempotent
        expect(device1.isClosed, isTrue);
        expect(() => device1.readSector(0), throwsStateError);
        expect(() => device1.writeSector(0, Uint8List(4096)), throwsStateError);
        expect(() => device1.flush(), throwsStateError);
        expect(() => device1.readRawSample(), throwsStateError);

        // Reopen same file from disk and verify both tiers survived intact!
        final device2 = FileBlockDevice.openOrCreate(
          path: containerPath,
          totalSectors: 64,
          crypto: crypto,
        );
        addTearDown(device2.close);

        final hidden = MultiTierVaultManager.tryMount(
          device: device2,
          crypto: crypto,
          passphrase: 'disk-hidden-pass',
          kdfParams: fastKdf,
        );
        expect(hidden, isNotNull);
        addTearDown(hidden!.dismount);
        expect(hidden.tier, VolumeTier.hidden);
        final buf = hidden.readFileToMemory(hidden.listEntries().single.id);
        expect(utf8.decode(buf.bytes), '{"secret":true}');
        buf.dispose();
      },
    );

    test(
      'VaultModels (StorageAllocation, VaultEntry.fromJson fallbacks, VolumeTier)',
      () {
        expect(VolumeTier.decoy.displayName, contains('Decoy'));
        expect(VolumeTier.hidden.displayName, contains('Hidden'));
        expect(VolumeTier.duress.displayName, contains('Duress'));

        final parsedFallback = VaultEntry.fromJson(const <String, Object?>{});
        expect(parsedFallback.id, '');
        expect(parsedFallback.parentId, 'root');
        expect(parsedFallback.name, 'unnamed');
        expect(parsedFallback.kind, VaultEntryKind.file);
        expect(parsedFallback.category, VaultFileCategory.documents);
        expect(parsedFallback.logicalBlocks, isEmpty);

        const alloc = StorageAllocation(
          totalSectors: 100,
          decoyUsedSectors: 20,
          hiddenUsedSectors: 30,
          sectorSizeBytes: 4096,
        );
        expect(alloc.unallocatedSectors, 50);
        expect(alloc.totalBytes, 409600);
        expect(alloc.decoyUsedBytes, 81920);
        expect(alloc.hiddenUsedBytes, 122880);
        expect(alloc.unallocatedBytes, 204800);
        expect(alloc.decoyFraction, closeTo(0.2, 1e-9));
        expect(alloc.hiddenFraction, closeTo(0.3, 1e-9));
        expect(alloc.unallocatedFraction, closeTo(0.5, 1e-9));

        const overAlloc = StorageAllocation(
          totalSectors: 10,
          decoyUsedSectors: 8,
          hiddenUsedSectors: 8,
          sectorSizeBytes: 4096,
        );
        expect(overAlloc.unallocatedSectors, 0);

        const zeroAlloc = StorageAllocation(
          totalSectors: 0,
          decoyUsedSectors: 0,
          hiddenUsedSectors: 0,
          sectorSizeBytes: 4096,
        );
        expect(zeroAlloc.decoyFraction, 0);
        expect(zeroAlloc.hiddenFraction, 0);
        expect(zeroAlloc.unallocatedFraction, 0);
      },
    );
  });
}
