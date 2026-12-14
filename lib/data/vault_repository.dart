import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/core.dart';
import '../crypto/crypto.dart';
import 'file_block_device.dart';

/// Metadata describing the local raw noise container managed by [VaultRepository].
class VaultContainerInfo {
  const VaultContainerInfo({
    required this.path,
    required this.fileName,
    required this.totalSectors,
    required this.sizeBytes,
    required this.isInitialized,
  });

  final String path;
  final String fileName;
  final int totalSectors;
  final int sizeBytes;
  final bool isInitialized;
}

/// Coordinates raw container persistence, multi-tier initialization, passphrase
/// authentication, live entropy auditing, and storage allocation telemetry.
class VaultRepository {
  VaultRepository({
    PhantomCryptoEngine? crypto,
    BlockDevice? deviceOverride,
    KdfParams kdfParams = const KdfParams(),
    String containerFileName = defaultContainerFileName,
    Future<Directory> Function()? documentsDirectoryResolver,
  }) : _crypto = crypto,
       _deviceOverride = deviceOverride,
       _kdfParams = kdfParams,
       _containerFileName = containerFileName,
       _documentsDirectoryResolver = documentsDirectoryResolver,
       _containerInfo = VaultContainerInfo(
         path: '',
         fileName: containerFileName,
         totalSectors: 0,
         sizeBytes: 0,
         isInitialized: false,
       );

  /// Innocuous default container filename stored inside the app documents dir.
  static const String defaultContainerFileName = 'cache_store_04.bin';

  PhantomCryptoEngine? _crypto;
  final BlockDevice? _deviceOverride;
  final KdfParams _kdfParams;
  final String _containerFileName;
  final Future<Directory> Function()? _documentsDirectoryResolver;

  BlockDevice? _device;
  VaultContainerInfo _containerInfo;
  bool _isInitialized = false;
  bool _hasSeededDefaultDemo = false;

  /// Active sector-addressable [BlockDevice] backing this repository.
  BlockDevice get device {
    final current = _device;
    if (!_isInitialized || current == null) {
      throw StateError(
        'VaultRepository has not been initialized. Call initialize() first.',
      );
    }
    return current;
  }

  /// Active cryptographic primitive implementation (native libsodium or pure Dart).
  PhantomCryptoEngine get crypto {
    final current = _crypto;
    if (!_isInitialized || current == null) {
      throw StateError(
        'VaultRepository has not been initialized. Call initialize() first.',
      );
    }
    return current;
  }

  /// Metadata snapshot for the managed raw binary container.
  VaultContainerInfo get containerInfo => _containerInfo;

  /// Whether the multi-tier demo vault has been seeded (or an existing container
  /// was already present on disk when [initialize] ran).
  bool get hasSeededDefaultDemo => _hasSeededDefaultDemo;

  /// Initializes the crypto engine and opens or creates the fixed-size raw
  /// noise container. Idempotent once initialized.
  Future<void> initialize({
    int totalSectors = PhantomConstants.defaultContainerSectors,
  }) async {
    if (_isInitialized) return;

    final resolvedCrypto =
        _crypto ?? await SodiumCryptoEngine.createBestAvailable();
    _crypto = resolvedCrypto;

    final override = _deviceOverride;
    if (override != null) {
      _device = override;
      _containerInfo = VaultContainerInfo(
        path: 'memory://$_containerFileName',
        fileName: _containerFileName,
        totalSectors: override.totalSectors,
        sizeBytes: override.totalSectors * override.sectorSize,
        isInitialized: true,
      );
      _isInitialized = true;
      return;
    }

    final directory = await (_documentsDirectoryResolver != null
        ? _documentsDirectoryResolver()
        : getApplicationDocumentsDirectory());
    final containerPath = p.join(directory.path, _containerFileName);
    final expectedBytes = totalSectors * PhantomConstants.sectorSize;
    final containerFile = File(containerPath);
    final existedWithExpectedSize =
        containerFile.existsSync() &&
        containerFile.lengthSync() == expectedBytes;

    final fileDevice = FileBlockDevice.openOrCreate(
      path: containerPath,
      totalSectors: totalSectors,
      crypto: resolvedCrypto,
    );

    _device = fileDevice;
    _containerInfo = VaultContainerInfo(
      path: containerPath,
      fileName: _containerFileName,
      totalSectors: fileDevice.totalSectors,
      sizeBytes: fileDevice.totalSectors * fileDevice.sectorSize,
      isInitialized: true,
    );
    _hasSeededDefaultDemo = existedWithExpectedSize;
    _isInitialized = true;
  }

  /// Formats Tier 0 (Decoy), Tier 1 (Hidden), and Duress volumes inside the
  /// single zero-signature container, enabling Read-Only Guard on Tier 0 so
  /// outer writes cannot collide with inner hidden sectors.
  Future<void> initializeDefaultMultiTierVault({
    String decoyPassphrase = 'phantom-decoy',
    String hiddenPassphrase = 'phantom-hidden',
    String duressPassphrase = 'phantom-duress',
  }) async {
    if (!_isInitialized) {
      await initialize();
    }

    MultiTierVaultManager.initializeMultiTierContainer(
      device: device,
      crypto: crypto,
      decoyPassphrase: decoyPassphrase,
      hiddenPassphrase: hiddenPassphrase,
      duressPassphrase: duressPassphrase,
      kdfParams: _kdfParams,
      enableDecoyReadOnlyGuard: true,
      seedDecoy: _seedDecoyVolume,
      seedHidden: _seedHiddenVolume,
      seedDuress: _seedDuressVolume,
    );
    _hasSeededDefaultDemo = true;
  }

  /// Attempts to derive keys and mount a matching tier from [passphrase] (and
  /// optional [customDomainTag]). Returns `null` silently on authentication
  /// failure to preserve plausible deniability.
  Future<PhantomVolume?> unlockWithPassphrase(
    String passphrase, {
    String? customDomainTag,
    void Function(double progress, String stage)? onProgress,
  }) async {
    if (!_isInitialized) {
      await initialize();
    }

    return MultiTierVaultManager.tryMount(
      device: device,
      crypto: crypto,
      passphrase: passphrase,
      customDomainTag: customDomainTag,
      kdfParams: _kdfParams,
      onProgress: onProgress,
    );
  }

  /// Reads up to [maxBytes] raw container bytes and computes live Shannon
  /// entropy, Chi-Square uniformity, and byte frequency distribution.
  EntropyReport computeLiveEntropy({int maxBytes = 262144}) {
    final sample = device.readRawSample(maxBytes: maxBytes);
    return EntropyAnalyzer.analyze(sample);
  }

  /// Computes container sector allocation telemetry without leaking hidden
  /// volume occupancy when only the outer decoy tier is mounted.
  StorageAllocation computeAllocation({
    PhantomVolume? activeVolume,
    int knownDecoySectors = 0,
    int knownHiddenSectors = 0,
  }) {
    final activeDevice = device;
    var decoySectors = knownDecoySectors;
    var hiddenSectors = knownHiddenSectors;

    if (activeVolume != null && activeVolume.isMounted) {
      switch (activeVolume.tier) {
        case VolumeTier.decoy:
          decoySectors = activeVolume.usedSectorCount;
        case VolumeTier.hidden:
          hiddenSectors = activeVolume.usedSectorCount;
        case VolumeTier.duress:
          decoySectors = activeVolume.usedSectorCount;
      }
    }

    return StorageAllocation(
      totalSectors: activeDevice.totalSectors,
      decoyUsedSectors: decoySectors,
      hiddenUsedSectors: hiddenSectors,
      sectorSizeBytes: activeDevice.sectorSize,
    );
  }

  /// Flushes and closes the underlying file handle if backed by [FileBlockDevice].
  Future<void> close() async {
    final current = _device;
    if (current is FileBlockDevice && !current.isClosed) {
      current.close();
    }
    _device = null;
    _isInitialized = false;
    _containerInfo = VaultContainerInfo(
      path: _containerInfo.path,
      fileName: _containerFileName,
      totalSectors: 0,
      sizeBytes: 0,
      isInitialized: false,
    );
  }

  static Uint8List _utf8(String text) => Uint8List.fromList(utf8.encode(text));

  static void _seedDecoyVolume(PhantomVolume decoy) {
    final tripsDir = decoy.createDirectory(name: 'Trips_2026');
    final workDir = decoy.createDirectory(name: 'Engineering_Docs');

    decoy.writeFile(
      name: 'Travel_Itinerary.md',
      plaintextBytes: _utf8(
        '# Kyoto & Osaka Autumn Itinerary\n\n'
        '## Day 1 — Arrival (Oct 14)\n'
        '- Land at KIX Terminal 1 at 14:25\n'
        '- Haruka Express to Kyoto Station (75 min)\n'
        '- Hotel check-in near Karasuma-Oike\n\n'
        '## Day 2 — Higashiyama & Philosopher Path\n'
        '- 07:30 Kiyomizu-dera early walk\n'
        '- Afternoon coffee at Nanzen-ji\n\n'
        '## Day 3 — Arashiyama & Nara\n'
        '- Bamboo grove sunrise walk + Uji tea stop\n',
      ),
      mimeType: 'text/markdown',
      category: VaultFileCategory.documents,
    );

    decoy.writeFile(
      name: 'Budget_2026.csv',
      plaintextBytes: _utf8(
        'Category,Q1_Planned,Q2_Planned,Q3_Planned,Q4_Planned,Notes\n'
        'Housing,5400,5400,5400,5400,Fixed lease\n'
        'Groceries,1350,1400,1400,1500,Weekly market\n'
        'Transit,420,420,450,450,Rail pass & fuel\n'
        'Travel,0,850,1600,600,Autumn trip reserve\n'
        'Hardware,300,0,450,200,SSD & cables\n',
      ),
      mimeType: 'text/csv',
      category: VaultFileCategory.projects,
    );

    decoy.writeFile(
      name: 'Architecture_Notes.txt',
      plaintextBytes: _utf8(
        'Mobile Storage Benchmarks — Local SQLite vs Raw File Cache\n'
        '==========================================================\n'
        '- 4 KiB page alignment reduces Android flash write amplification.\n'
        '- Sequential reads sustain > 180 MB/s on UFS 3.1 devices.\n'
        '- Prefer atomic flush boundaries before app lifecycle pause.\n'
        '- Target cold startup latency under 350 ms on mid-range ARM64.\n',
      ),
      mimeType: 'text/plain',
      category: VaultFileCategory.documents,
    );

    decoy.writeFile(
      name: 'release_manifest.json',
      plaintextBytes: _utf8(
        '{\n'
        '  "app": "cache-sync-client",\n'
        '  "channel": "stable",\n'
        '  "version": "2.4.1",\n'
        '  "buildDate": "2026-09-18",\n'
        '  "artifacts": [\n'
        '    {"target": "arm64-v8a", "sha256": "8f2c1b9e4401a6d2"},\n'
        '    {"target": "x86_64", "sha256": "3b91d7e05c22fa10"}\n'
        '  ]\n'
        '}\n',
      ),
      mimeType: 'application/json',
      category: VaultFileCategory.source,
    );

    decoy.writeFile(
      name: 'Packing_Checklist.txt',
      parentId: tripsDir.id,
      plaintextBytes: _utf8(
        '- Passport + photocopy\n'
        '- USB-C GaN charger (65W)\n'
        '- Rain shell & compact umbrella\n'
        '- Transit IC card\n',
      ),
      mimeType: 'text/plain',
      category: VaultFileCategory.documents,
    );

    decoy.writeFile(
      name: 'Sprint_Retro_Q3.md',
      parentId: workDir.id,
      plaintextBytes: _utf8(
        '# Q3 Sprint Retrospective\n\n'
        '- Reduced CI build duration by 28%.\n'
        '- Completed offline caching refactor for Android 14.\n'
        '- Next quarter focus: battery telemetry and accessibility audits.\n',
      ),
      mimeType: 'text/markdown',
      category: VaultFileCategory.projects,
    );
  }

  static void _seedHiddenVolume(PhantomVolume hidden) {
    final evidenceDir = hidden.createDirectory(name: 'Evidence_Chain');
    final keysDir = hidden.createDirectory(name: 'Offline_Keys');

    hidden.writeFile(
      name: 'Seed_Phrase_Recovery.txt',
      plaintextBytes: _utf8(
        'COLD STORAGE RECOVERY RECORD (OFFLINE ONLY)\n'
        '===========================================\n'
        'Vault Profile : Multisig 2-of-3 Hardware Signer B\n'
        'Derivation    : m/84h/0h/0h\n'
        'Mnemonic      : [DEMO PLACEHOLDER — DO NOT FUND]\n'
        '                harbor velvet orbit timber canyon\n'
        '                quartz ember pulse meadow cipher\n'
        '                lantern summit\n'
        'Verification  : Fingerprint 7D4A-91C2\n',
      ),
      mimeType: 'text/plain',
      category: VaultFileCategory.documents,
    );

    hidden.writeFile(
      name: 'Whistleblower_Dossier.md',
      plaintextBytes: _utf8(
        '# Confidential Investigative Dossier — Case #4419\n\n'
        '## Source Protection Protocol\n'
        '- All transcripts decrypted strictly in volatile RAM.\n'
        '- Zero cloud synchronization, zero telemetry, zero cleartext cache.\n\n'
        '## Timeline of Disclosed Records\n'
        '1. **2026-04-11**: Internal compliance memo flagged unlogged exports.\n'
        '2. **2026-06-03**: Audit trail checksum mismatch confirmed across 14 lots.\n'
        '3. **2026-08-19**: Corroborating ledger hashes archived in offline bundle.\n',
      ),
      mimeType: 'text/markdown',
      category: VaultFileCategory.documents,
    );

    hidden.writeFile(
      name: 'cipher_audit.dart',
      plaintextBytes: _utf8(
        '// PhantomFS Cryptographic Verification Checklist\n'
        'void verifyInvariants() {\n'
        '  // 1. Sector size = 4096 bytes (4080B payload + 16B Poly1305 MAC)\n'
        '  // 2. Nonce = BLAKE2b-192(K_enc, epoch || block || generation)\n'
        '  // 3. Physical sector = 4-round Feistel_Kperm(logicalBlock)\n'
        '  // 4. Unallocated space = uniform CSPRNG (Shannon H >= 7.99 b/B)\n'
        '  assert(4080 + 16 == 4096);\n'
        '}\n',
      ),
      mimeType: 'text/x-dart',
      category: VaultFileCategory.source,
    );

    hidden.writeFile(
      name: 'keys_archive.tar.enc',
      plaintextBytes: _utf8(
        '-----BEGIN DETACHED ARCHIVE MANIFEST-----\n'
        'Bundle-ID: offline-ed25519-2026-09\n'
        'Cipher: XChaCha20-Poly1305-IETF\n'
        'KDF: Argon2id (64 MiB, p=4, t=3)\n'
        'Payload-Digest: b2b-256:9e41c0a8f7123d5a008c4f1e72b963d4\n'
        '-----END DETACHED ARCHIVE MANIFEST-----\n',
      ),
      mimeType: 'application/octet-stream',
      category: VaultFileCategory.archives,
    );

    hidden.writeFile(
      name: 'Chain_Of_Custody.txt',
      parentId: evidenceDir.id,
      plaintextBytes: _utf8(
        'Custody Log (Air-Gapped Handover)\n'
        '---------------------------------\n'
        'Entry 01: Original media imaged with write-blocker.\n'
        'Entry 02: BLAKE2b digest verified against sealed witness envelope.\n',
      ),
      mimeType: 'text/plain',
      category: VaultFileCategory.projects,
    );

    hidden.writeFile(
      name: 'PGP_Subkey_Expiry.txt',
      parentId: keysDir.id,
      plaintextBytes: _utf8(
        'Primary Certify Key : Offline YubiKey (expires 2029-01-01)\n'
        'Signing Subkey      : Rotate every 12 months\n'
        'Encryption Subkey   : Rotate every 12 months\n',
      ),
      mimeType: 'text/plain',
      category: VaultFileCategory.archives,
    );
  }

  static void _seedDuressVolume(PhantomVolume duress) {
    duress.writeFile(
      name: 'Shopping_List.txt',
      plaintextBytes: _utf8(
        'Weekend Errands\n'
        '- Coffee beans (medium roast)\n'
        '- Oat milk\n'
        '- Sourdough loaf\n'
        '- AA batteries\n',
      ),
      mimeType: 'text/plain',
      category: VaultFileCategory.documents,
    );
  }
}
