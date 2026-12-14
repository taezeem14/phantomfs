import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../constants.dart';
import '../crypto/crypto_engine.dart';
import '../crypto/key_derivation.dart';
import '../feistel/feistel_sector_mapper.dart';
import '../models/vault_models.dart';
import '../storage/block_device.dart';
import '../storage/encrypted_sector_store.dart';

/// Thrown when a PhantomFS volume operation violates capacity, guard, or
/// structural constraints.
class PhantomVolumeException implements Exception {
  const PhantomVolumeException(this.message);

  final String message;

  @override
  String toString() => 'PhantomVolumeException: $message';
}

/// Copy-on-Write (CoW) encrypted mini-filesystem over [EncryptedSectorStore].
///
/// The encrypted superblock lives at logical block `0` (mapped to a
/// key-dependent physical sector via [FeistelSectorMapper]) with
/// `writeGeneration = 0` so mounting requires only passphrase, domain tag, and
/// container bytes.
class PhantomVolume {
  PhantomVolume._({
    required BlockDevice device,
    required PhantomCryptoEngine crypto,
    required VolumeKeyMaterial keys,
    required FeistelSectorMapper mapper,
    required EncryptedSectorStore store,
    required int version,
    required VolumeTier tier,
    required String domainTag,
    required int volumeGeneration,
    required bool readOnlyGuard,
    required int logicalStartBlock,
    required int logicalEndBlock,
    required List<VaultEntry> entries,
    required Map<int, int> blockGenerations,
    required List<int> overflowBlocks,
    required Set<int> protectedPhysicalSectors,
  }) : _device = device,
       _crypto = crypto,
       _keys = keys,
       _mapper = mapper,
       _store = store,
       _version = version,
       _tier = tier,
       _domainTag = domainTag,
       _volumeGeneration = volumeGeneration,
       _readOnlyGuard = readOnlyGuard,
       _logicalStartBlock = logicalStartBlock,
       _logicalEndBlock = logicalEndBlock,
       _entries = entries,
       _blockGenerations = blockGenerations,
       _overflowBlocks = overflowBlocks,
       _protectedPhysicalSectors = protectedPhysicalSectors;

  static const int _lengthPrefixBytes = 4;
  static const int _maxFramedPayloadBytes =
      PhantomConstants.sectorPayloadBytes - _lengthPrefixBytes;

  final BlockDevice _device;
  final PhantomCryptoEngine _crypto;
  final VolumeKeyMaterial _keys;
  final FeistelSectorMapper _mapper;
  final EncryptedSectorStore _store;

  final int _version;
  final VolumeTier _tier;
  final String _domainTag;
  int _volumeGeneration;
  bool _readOnlyGuard;
  final int _logicalStartBlock;
  final int _logicalEndBlock;
  final List<VaultEntry> _entries;
  final Map<int, int> _blockGenerations;
  final List<int> _overflowBlocks;
  final Set<int> _protectedPhysicalSectors;

  bool _mounted = true;

  /// Formats a fresh PhantomFS volume tier inside [device] and returns it
  /// mounted.
  static PhantomVolume formatVolume({
    required BlockDevice device,
    required PhantomCryptoEngine crypto,
    required String passphrase,
    required VolumeTier tier,
    String? customDomainTag,
    KdfParams kdfParams = const KdfParams(),
    bool readOnlyGuard = false,
    Set<int> avoidPhysicalSectors = const <int>{},
  }) {
    final effectiveDomainTag =
        (customDomainTag != null && customDomainTag.isNotEmpty)
        ? customDomainTag
        : tier.defaultDomainTag;

    final keys = PhantomKeyDerivation.deriveVolumeKeys(
      passphrase: passphrase,
      domainTag: effectiveDomainTag,
      crypto: crypto,
      params: kdfParams,
    );

    try {
      final mapper = FeistelSectorMapper(
        permutationKey: keys.permutationKey,
        totalSectors: device.totalSectors,
        crypto: crypto,
      );

      if (avoidPhysicalSectors.contains(mapper.rootSuperblockSector)) {
        throw PhantomVolumeException(
          'Root superblock physical sector ${mapper.rootSuperblockSector} '
          'collides with a protected sector',
        );
      }

      final store = EncryptedSectorStore(
        device: device,
        mapper: mapper,
        keys: keys,
        crypto: crypto,
      );

      final volume = PhantomVolume._(
        device: device,
        crypto: crypto,
        keys: keys,
        mapper: mapper,
        store: store,
        version: PhantomConstants.superblockVersion,
        tier: tier,
        domainTag: effectiveDomainTag,
        volumeGeneration: 1,
        readOnlyGuard: readOnlyGuard,
        logicalStartBlock: 1,
        logicalEndBlock: device.totalSectors,
        entries: <VaultEntry>[],
        blockGenerations: <int, int>{},
        overflowBlocks: <int>[],
        protectedPhysicalSectors: Set<int>.of(avoidPhysicalSectors),
      );

      volume._commitSuperblock(allowWhenReadOnly: true);
      device.flush();
      return volume;
    } catch (_) {
      keys.dispose();
      rethrow;
    }
  }

  /// Attempts to mount an existing PhantomFS volume tier from [device].
  ///
  /// Throws [PhantomAuthException] if the passphrase/domain tag does not
  /// authenticate or if the superblock ciphertext is tampered.
  static PhantomVolume mountVolume({
    required BlockDevice device,
    required PhantomCryptoEngine crypto,
    required String passphrase,
    required VolumeTier tier,
    String? customDomainTag,
    KdfParams kdfParams = const KdfParams(),
    void Function(double progress, String stage)? onProgress,
  }) {
    final effectiveDomainTag =
        (customDomainTag != null && customDomainTag.isNotEmpty)
        ? customDomainTag
        : tier.defaultDomainTag;

    final keys = PhantomKeyDerivation.deriveVolumeKeys(
      passphrase: passphrase,
      domainTag: effectiveDomainTag,
      crypto: crypto,
      params: kdfParams,
      onProgress: onProgress,
    );

    try {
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

      final rootPlaintext = store.readLogicalBlock(0, writeGeneration: 0);
      Map<String, Object?> rootJson;
      try {
        rootJson = _decodeFramedJson(rootPlaintext);
      } finally {
        crypto.secureZeroMemory(rootPlaintext);
      }

      final version = rootJson['version'];
      if (version is! int || version != PhantomConstants.superblockVersion) {
        throw const PhantomAuthException('Unsupported superblock version');
      }

      final storedDomainTag = rootJson['domainTag'];
      if (storedDomainTag is! String || storedDomainTag != effectiveDomainTag) {
        throw const PhantomAuthException('Superblock domain tag mismatch');
      }

      final storedTierName = rootJson['tier'] as String?;
      final parsedTier = VolumeTier.values.firstWhere(
        (t) => t.name == storedTierName,
        orElse: () => tier,
      );

      final volumeGeneration = rootJson['volumeGeneration'] as int? ?? 1;
      final readOnlyGuard = rootJson['readOnlyGuard'] as bool? ?? false;
      final logicalStartBlock = rootJson['logicalStartBlock'] as int? ?? 1;
      final logicalEndBlock =
          rootJson['logicalEndBlock'] as int? ?? device.totalSectors;

      final overflowBlocks = _parseIntList(rootJson['overflowBlocks']);
      final overflowGenerations = _parseIntMap(
        rootJson['overflowBlockGenerations'],
      );

      Map<String, Object?> catalogJson;
      if (overflowBlocks.isEmpty) {
        catalogJson = rootJson;
      } else {
        final builder = BytesBuilder(copy: true);
        for (final blockIndex in overflowBlocks) {
          final gen = overflowGenerations[blockIndex] ?? 1;
          final chunkPlain = store.readLogicalBlock(
            blockIndex,
            writeGeneration: gen,
          );
          try {
            final framed = _extractFramedBytes(chunkPlain);
            builder.add(framed);
          } finally {
            crypto.secureZeroMemory(chunkPlain);
          }
        }
        final assembledBytes = builder.takeBytes();
        try {
          final decoded = jsonDecode(utf8.decode(assembledBytes));
          if (decoded is! Map<String, Object?>) {
            throw const PhantomAuthException('Invalid overflow catalog JSON');
          }
          catalogJson = decoded;
        } on FormatException {
          throw const PhantomAuthException('Corrupt overflow catalog JSON');
        } finally {
          crypto.secureZeroMemory(assembledBytes);
        }
      }

      final rawEntries = catalogJson['entries'];
      final entries = <VaultEntry>[];
      if (rawEntries is List<Object?>) {
        for (final item in rawEntries) {
          if (item is Map<String, Object?>) {
            entries.add(VaultEntry.fromJson(item));
          }
        }
      }

      final blockGenerations = _parseIntMap(catalogJson['blockGenerations']);
      for (final entry in overflowGenerations.entries) {
        final existing = blockGenerations[entry.key] ?? 0;
        if (entry.value > existing) {
          blockGenerations[entry.key] = entry.value;
        }
      }

      final protectedPhysicalSectors = _parseIntList(
        catalogJson['protectedPhysicalSectors'],
      ).toSet();

      return PhantomVolume._(
        device: device,
        crypto: crypto,
        keys: keys,
        mapper: mapper,
        store: store,
        version: version,
        tier: parsedTier,
        domainTag: storedDomainTag,
        volumeGeneration: volumeGeneration,
        readOnlyGuard: readOnlyGuard,
        logicalStartBlock: logicalStartBlock,
        logicalEndBlock: logicalEndBlock,
        entries: entries,
        blockGenerations: blockGenerations,
        overflowBlocks: overflowBlocks,
        protectedPhysicalSectors: protectedPhysicalSectors,
      );
    } catch (_) {
      keys.dispose();
      rethrow;
    }
  }

  /// Active volume tier.
  VolumeTier get tier => _tier;

  /// Active domain separation tag.
  String get domainTag => _domainTag;

  /// Total physical sectors in the backing container.
  int get totalSectors => _device.totalSectors;

  /// Physical sector index of the encrypted root superblock.
  int get rootPhysicalSector => _mapper.rootSuperblockSector;

  /// Number of sectors currently occupied by this volume (superblock +
  /// overflow catalog blocks + file data blocks).
  int get usedSectorCount => occupiedPhysicalSectors.length;

  /// Monotonically increasing superblock commit counter.
  int get volumeGeneration => _volumeGeneration;

  /// When `true`, write/delete mutations are rejected to prevent accidental
  /// corruption of a coexisting hidden tier.
  bool get readOnlyGuard => _readOnlyGuard;

  /// Whether this volume is currently mounted with live keys in RAM.
  bool get isMounted => _mounted && !_keys.isDisposed;

  /// Physical sector indices currently occupied by this volume.
  Set<int> get occupiedPhysicalSectors {
    _ensureMounted();
    final occupied = <int>{_mapper.logicalToPhysical(0)};
    for (final block in _overflowBlocks) {
      occupied.add(_mapper.logicalToPhysical(block));
    }
    for (final entry in _entries) {
      for (final block in entry.logicalBlocks) {
        occupied.add(_mapper.logicalToPhysical(block));
      }
    }
    return Set<int>.unmodifiable(occupied);
  }

  /// Lists entries filtered by [parentId], [category], and optional
  /// case-insensitive [searchQuery].
  List<VaultEntry> listEntries({
    String parentId = 'root',
    VaultFileCategory category = VaultFileCategory.all,
    String? searchQuery,
  }) {
    _ensureMounted();
    final normalizedQuery = searchQuery?.trim().toLowerCase() ?? '';
    final hasSearch = normalizedQuery.isNotEmpty;

    final matches = _entries.where((entry) {
      if (hasSearch) {
        if (!entry.name.toLowerCase().contains(normalizedQuery)) {
          return false;
        }
        if (parentId != 'root' && entry.parentId != parentId) {
          return false;
        }
      } else {
        if (entry.parentId != parentId) {
          return false;
        }
      }

      if (category != VaultFileCategory.all && entry.category != category) {
        return false;
      }
      return true;
    }).toList();

    matches.sort((a, b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return List<VaultEntry>.unmodifiable(matches);
  }

  /// Retrieves an entry by its unique [entryId], or `null` if absent.
  VaultEntry? getEntry(String entryId) {
    _ensureMounted();
    for (final entry in _entries) {
      if (entry.id == entryId) {
        return entry;
      }
    }
    return null;
  }

  /// Creates a new directory under [parentId] and commits the superblock.
  VaultEntry createDirectory({required String name, String parentId = 'root'}) {
    _ensureWritable();
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const PhantomVolumeException('Directory name cannot be empty');
    }
    _validateParentDirectory(parentId);

    for (final existing in _entries) {
      if (existing.parentId == parentId && existing.name == trimmedName) {
        throw PhantomVolumeException(
          'An entry named "$trimmedName" already exists in this folder',
        );
      }
    }

    final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    final entry = VaultEntry(
      id: _generateEntryId(),
      parentId: parentId,
      name: trimmedName,
      kind: VaultEntryKind.directory,
      sizeBytes: 0,
      createdAtUtcMs: nowMs,
      modifiedAtUtcMs: nowMs,
      mimeType: 'inode/directory',
      category: VaultFileCategory.projects,
      logicalBlocks: const <int>[],
    );

    final previousGeneration = _volumeGeneration;
    _entries.add(entry);
    _volumeGeneration += 1;
    try {
      _commitSuperblock();
      _device.flush();
    } catch (_) {
      _entries.remove(entry);
      _volumeGeneration = previousGeneration;
      rethrow;
    }

    return entry;
  }

  /// Writes or Copy-on-Write replaces a file inside [parentId].
  ///
  /// Allocates fresh free logical blocks (avoiding [protectedPhysicalSectors]
  /// and live blocks), encrypts 4080-byte chunks, commits the updated
  /// superblock, and wipes any replaced blocks to CSPRNG noise.
  VaultEntry writeFile({
    required String name,
    required Uint8List plaintextBytes,
    String parentId = 'root',
    String? mimeType,
    VaultFileCategory? category,
  }) {
    _ensureWritable();
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw const PhantomVolumeException('File name cannot be empty');
    }
    _validateParentDirectory(parentId);

    VaultEntry? existingEntry;
    var existingIndex = -1;
    for (var i = 0; i < _entries.length; i++) {
      final candidate = _entries[i];
      if (candidate.parentId == parentId && candidate.name == trimmedName) {
        if (candidate.isDirectory) {
          throw PhantomVolumeException(
            'Cannot overwrite directory "$trimmedName" with a file',
          );
        }
        existingEntry = candidate;
        existingIndex = i;
        break;
      }
    }

    final neededBlocks = plaintextBytes.isEmpty
        ? 0
        : (plaintextBytes.length + PhantomConstants.sectorPayloadBytes - 1) ~/
              PhantomConstants.sectorPayloadBytes;

    final allocatedBlocks = _allocateFreeLogicalBlocks(neededBlocks);
    final savedBlockGenerations = <int, int?>{};
    final writtenBlocks = <int>[];

    try {
      for (var i = 0; i < allocatedBlocks.length; i++) {
        final blockIndex = allocatedBlocks[i];
        final start = i * PhantomConstants.sectorPayloadBytes;
        final end = math.min(
          start + PhantomConstants.sectorPayloadBytes,
          plaintextBytes.length,
        );
        final chunk = Uint8List.sublistView(plaintextBytes, start, end);

        savedBlockGenerations[blockIndex] = _blockGenerations[blockIndex];
        final nextGen = (_blockGenerations[blockIndex] ?? 0) + 1;
        _store.writeLogicalBlock(blockIndex, chunk, writeGeneration: nextGen);
        _blockGenerations[blockIndex] = nextGen;
        writtenBlocks.add(blockIndex);
      }

      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      final resolvedMime = mimeType ?? _inferMimeType(trimmedName);
      final resolvedCategory =
          category ?? _inferCategory(trimmedName, resolvedMime);

      final updatedEntry = VaultEntry(
        id: existingEntry?.id ?? _generateEntryId(),
        parentId: parentId,
        name: trimmedName,
        kind: VaultEntryKind.file,
        sizeBytes: plaintextBytes.length,
        createdAtUtcMs: existingEntry?.createdAtUtcMs ?? nowMs,
        modifiedAtUtcMs: nowMs,
        mimeType: resolvedMime,
        category: resolvedCategory,
        logicalBlocks: List<int>.unmodifiable(allocatedBlocks),
      );

      final previousGeneration = _volumeGeneration;
      if (existingIndex >= 0) {
        _entries[existingIndex] = updatedEntry;
      } else {
        _entries.add(updatedEntry);
      }
      _volumeGeneration += 1;

      try {
        _commitSuperblock();
      } catch (_) {
        if (existingIndex >= 0 && existingEntry != null) {
          _entries[existingIndex] = existingEntry;
        } else {
          _entries.removeLast();
        }
        _volumeGeneration = previousGeneration;
        rethrow;
      }

      if (existingEntry != null) {
        for (final oldBlock in existingEntry.logicalBlocks) {
          _store.wipeLogicalBlockToNoise(oldBlock);
        }
      }

      _device.flush();
      return updatedEntry;
    } catch (_) {
      for (final block in writtenBlocks) {
        _store.wipeLogicalBlockToNoise(block);
      }
      for (final kv in savedBlockGenerations.entries) {
        if (kv.value == null) {
          _blockGenerations.remove(kv.key);
        } else {
          _blockGenerations[kv.key] = kv.value!;
        }
      }
      rethrow;
    }
  }

  /// Decrypts all sectors of [entryId] into a fresh [VolatileFileBuffer]
  /// truncated to exact file size.
  VolatileFileBuffer readFileToMemory(String entryId) {
    _ensureMounted();
    final entry = getEntry(entryId);
    if (entry == null || !entry.isFile) {
      throw PhantomVolumeException('File entry not found: $entryId');
    }

    final output = Uint8List(entry.sizeBytes);
    var offset = 0;

    for (final blockIndex in entry.logicalBlocks) {
      final generation = _blockGenerations[blockIndex] ?? 1;
      final blockPlain = _store.readLogicalBlock(
        blockIndex,
        writeGeneration: generation,
      );
      try {
        final remaining = entry.sizeBytes - offset;
        final toCopy = remaining < blockPlain.length
            ? remaining
            : blockPlain.length;
        if (toCopy > 0) {
          output.setRange(offset, offset + toCopy, blockPlain);
          offset += toCopy;
        }
      } finally {
        _crypto.secureZeroMemory(blockPlain);
      }
    }

    return VolatileFileBuffer(entry: entry, bytes: output);
  }

  /// Deletes [entryId] (recursively removing descendants for directories),
  /// commits the updated superblock, and wipes all freed physical sectors to
  /// fresh CSPRNG noise.
  void deleteEntry(String entryId) {
    _ensureWritable();
    final target = getEntry(entryId);
    if (target == null) {
      throw PhantomVolumeException('Entry not found: $entryId');
    }

    final idsToDelete = <String>{entryId};
    if (target.isDirectory) {
      var added = true;
      while (added) {
        added = false;
        for (final candidate in _entries) {
          if (!idsToDelete.contains(candidate.id) &&
              idsToDelete.contains(candidate.parentId)) {
            idsToDelete.add(candidate.id);
            added = true;
          }
        }
      }
    }

    final freedBlocks = <int>[];
    final removedEntries = <VaultEntry>[];
    for (final entry in _entries) {
      if (idsToDelete.contains(entry.id)) {
        removedEntries.add(entry);
        freedBlocks.addAll(entry.logicalBlocks);
      }
    }

    final previousGeneration = _volumeGeneration;
    _entries.removeWhere((e) => idsToDelete.contains(e.id));
    _volumeGeneration += 1;

    try {
      _commitSuperblock();
    } catch (_) {
      _entries.addAll(removedEntries);
      _volumeGeneration = previousGeneration;
      rethrow;
    }

    for (final block in freedBlocks) {
      _store.wipeLogicalBlockToNoise(block);
    }
    _device.flush();
  }

  /// Toggles the Read-Only Guard flag and persists the updated superblock.
  void setReadOnlyGuard(bool enabled) {
    _ensureMounted();
    final previousGuard = _readOnlyGuard;
    final previousGeneration = _volumeGeneration;

    _readOnlyGuard = enabled;
    _volumeGeneration += 1;
    try {
      _commitSuperblock(allowWhenReadOnly: true);
      _device.flush();
    } catch (_) {
      _readOnlyGuard = previousGuard;
      _volumeGeneration = previousGeneration;
      rethrow;
    }
  }

  /// Dismounts the volume, immediately zeroizing volatile key material and
  /// clearing in-memory filesystem state.
  void dismount() {
    if (!_mounted) {
      return;
    }
    _keys.dispose();
    _entries.clear();
    _blockGenerations.clear();
    _overflowBlocks.clear();
    _protectedPhysicalSectors.clear();
    _mounted = false;
  }

  void _ensureMounted() {
    if (!isMounted) {
      throw const PhantomVolumeException('Volume is not mounted');
    }
  }

  void _ensureWritable() {
    _ensureMounted();
    if (_readOnlyGuard) {
      throw const PhantomVolumeException(
        'Write rejected: Read-Only Guard is active on this volume',
      );
    }
  }

  void _validateParentDirectory(String parentId) {
    if (parentId == 'root') {
      return;
    }
    final parent = getEntry(parentId);
    if (parent == null || !parent.isDirectory) {
      throw PhantomVolumeException('Parent directory not found: $parentId');
    }
  }

  Set<int> _currentAllocatedLogicalBlocks({
    Set<int> extraExcluded = const <int>{},
  }) {
    final used = <int>{0, ..._overflowBlocks, ...extraExcluded};
    for (final entry in _entries) {
      used.addAll(entry.logicalBlocks);
    }
    return used;
  }

  List<int> _allocateFreeLogicalBlocks(
    int count, {
    Set<int> extraExcluded = const <int>{},
  }) {
    if (count == 0) {
      return const <int>[];
    }
    final used = _currentAllocatedLogicalBlocks(extraExcluded: extraExcluded);
    final allocated = <int>[];
    for (var b = _logicalStartBlock; b < _logicalEndBlock; b++) {
      if (used.contains(b)) {
        continue;
      }
      final physical = _mapper.logicalToPhysical(b);
      if (_protectedPhysicalSectors.contains(physical)) {
        continue;
      }
      allocated.add(b);
      if (allocated.length == count) {
        return allocated;
      }
    }
    throw PhantomVolumeException(
      'Container full: unable to allocate $count sector(s)',
    );
  }

  void _commitSuperblock({bool allowWhenReadOnly = false}) {
    _ensureMounted();
    if (!allowWhenReadOnly && _readOnlyGuard) {
      throw const PhantomVolumeException(
        'Superblock write blocked by Read-Only Guard',
      );
    }

    final fullPayloadMap = <String, Object?>{
      'version': _version,
      'tier': _tier.name,
      'domainTag': _domainTag,
      'volumeGeneration': _volumeGeneration,
      'readOnlyGuard': _readOnlyGuard,
      'logicalStartBlock': _logicalStartBlock,
      'logicalEndBlock': _logicalEndBlock,
      'overflowBlocks': const <int>[],
      'entries': <Map<String, Object?>>[
        for (final entry in _entries) entry.toJson(),
      ],
      'blockGenerations': <String, int>{
        for (final kv in _blockGenerations.entries) '${kv.key}': kv.value,
      },
      'protectedPhysicalSectors': _protectedPhysicalSectors.toList(
        growable: false,
      ),
    };

    final fullJsonBytes = Uint8List.fromList(
      utf8.encode(jsonEncode(fullPayloadMap)),
    );

    final oldOverflowBlocks = List<int>.of(_overflowBlocks);

    try {
      if (fullJsonBytes.length <= _maxFramedPayloadBytes) {
        final framed = _framePayload(fullJsonBytes);
        try {
          _store.writeLogicalBlock(0, framed, writeGeneration: 0);
        } finally {
          _crypto.secureZeroMemory(framed);
        }
        _overflowBlocks.clear();
        for (final oldBlock in oldOverflowBlocks) {
          _store.wipeLogicalBlockToNoise(oldBlock);
        }
        return;
      }

      // Overflow catalog path: split JSON across freshly allocated CoW blocks.
      final chunkCount =
          (fullJsonBytes.length + _maxFramedPayloadBytes - 1) ~/
          _maxFramedPayloadBytes;
      final newOverflowBlocks = _allocateFreeLogicalBlocks(
        chunkCount,
        extraExcluded: oldOverflowBlocks.toSet(),
      );

      final overflowBlockGenerations = <String, int>{};
      final savedGenerations = <int, int?>{};
      final writtenOverflowBlocks = <int>[];

      try {
        for (var i = 0; i < newOverflowBlocks.length; i++) {
          final blockIndex = newOverflowBlocks[i];
          final start = i * _maxFramedPayloadBytes;
          final end = math.min(
            start + _maxFramedPayloadBytes,
            fullJsonBytes.length,
          );
          final chunk = Uint8List.sublistView(fullJsonBytes, start, end);
          final framedChunk = _framePayload(chunk);

          savedGenerations[blockIndex] = _blockGenerations[blockIndex];
          final nextGen = (_blockGenerations[blockIndex] ?? 0) + 1;

          try {
            _store.writeLogicalBlock(
              blockIndex,
              framedChunk,
              writeGeneration: nextGen,
            );
          } finally {
            _crypto.secureZeroMemory(framedChunk);
          }

          _blockGenerations[blockIndex] = nextGen;
          overflowBlockGenerations['$blockIndex'] = nextGen;
          writtenOverflowBlocks.add(blockIndex);
        }

        final envelopeMap = <String, Object?>{
          'version': _version,
          'tier': _tier.name,
          'domainTag': _domainTag,
          'volumeGeneration': _volumeGeneration,
          'readOnlyGuard': _readOnlyGuard,
          'logicalStartBlock': _logicalStartBlock,
          'logicalEndBlock': _logicalEndBlock,
          'overflowBlocks': newOverflowBlocks,
          'overflowBlockGenerations': overflowBlockGenerations,
        };
        final envelopeBytes = Uint8List.fromList(
          utf8.encode(jsonEncode(envelopeMap)),
        );
        if (envelopeBytes.length > _maxFramedPayloadBytes) {
          throw const PhantomVolumeException(
            'Overflow catalog header exceeds root superblock capacity',
          );
        }

        final framedEnvelope = _framePayload(envelopeBytes);
        try {
          _store.writeLogicalBlock(0, framedEnvelope, writeGeneration: 0);
        } finally {
          _crypto.secureZeroMemory(framedEnvelope);
          _crypto.secureZeroMemory(envelopeBytes);
        }

        _overflowBlocks
          ..clear()
          ..addAll(newOverflowBlocks);

        for (final oldBlock in oldOverflowBlocks) {
          _store.wipeLogicalBlockToNoise(oldBlock);
        }
      } catch (_) {
        for (final block in writtenOverflowBlocks) {
          _store.wipeLogicalBlockToNoise(block);
        }
        for (final kv in savedGenerations.entries) {
          if (kv.value == null) {
            _blockGenerations.remove(kv.key);
          } else {
            _blockGenerations[kv.key] = kv.value!;
          }
        }
        rethrow;
      }
    } finally {
      _crypto.secureZeroMemory(fullJsonBytes);
    }
  }

  String _generateEntryId() {
    final random = _crypto.randomBytes(16);
    final buffer = StringBuffer();
    for (final byte in random) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  static Uint8List _framePayload(Uint8List payload) {
    final framed = Uint8List(_lengthPrefixBytes + payload.length);
    final header = ByteData.sublistView(framed, 0, _lengthPrefixBytes);
    header.setUint32(0, payload.length, Endian.little);
    framed.setRange(_lengthPrefixBytes, framed.length, payload);
    return framed;
  }

  static Uint8List _extractFramedBytes(Uint8List plaintextBlock) {
    if (plaintextBlock.length < _lengthPrefixBytes) {
      throw const PhantomAuthException('Truncated superblock payload');
    }
    final header = ByteData.sublistView(plaintextBlock, 0, _lengthPrefixBytes);
    final payloadLength = header.getUint32(0, Endian.little);
    if (payloadLength == 0 ||
        payloadLength > plaintextBlock.length - _lengthPrefixBytes) {
      throw const PhantomAuthException('Invalid superblock payload length');
    }
    return Uint8List.sublistView(
      plaintextBlock,
      _lengthPrefixBytes,
      _lengthPrefixBytes + payloadLength,
    );
  }

  static Map<String, Object?> _decodeFramedJson(Uint8List plaintextBlock) {
    final jsonBytes = _extractFramedBytes(plaintextBlock);
    try {
      final decoded = jsonDecode(utf8.decode(jsonBytes));
      if (decoded is! Map<String, Object?>) {
        throw const PhantomAuthException(
          'Superblock payload is not a JSON map',
        );
      }
      return decoded;
    } on FormatException {
      throw const PhantomAuthException('Corrupt superblock JSON payload');
    }
  }

  static List<int> _parseIntList(Object? raw) {
    if (raw is! List<Object?>) {
      return <int>[];
    }
    return raw.whereType<int>().toList();
  }

  static Map<int, int> _parseIntMap(Object? raw) {
    if (raw is! Map<String, Object?>) {
      return <int, int>{};
    }
    final parsed = <int, int>{};
    for (final entry in raw.entries) {
      final key = int.tryParse(entry.key);
      final value = entry.value;
      if (key != null && value is int) {
        parsed[key] = value;
      }
    }
    return parsed;
  }

  static String _inferMimeType(String filename) {
    final lower = filename.toLowerCase();
    final dotIndex = lower.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == lower.length - 1) {
      return 'application/octet-stream';
    }
    final ext = lower.substring(dotIndex + 1);
    return switch (ext) {
      'txt' || 'log' => 'text/plain',
      'md' => 'text/markdown',
      'json' => 'application/json',
      'yaml' || 'yml' => 'application/x-yaml',
      'pdf' => 'application/pdf',
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'svg' => 'image/svg+xml',
      'zip' => 'application/zip',
      'gz' || 'tgz' => 'application/gzip',
      'tar' => 'application/x-tar',
      'dart' ||
      'py' ||
      'rs' ||
      'c' ||
      'cpp' ||
      'h' ||
      'js' ||
      'ts' ||
      'sh' => 'text/x-source',
      'csv' => 'text/csv',
      'html' || 'htm' => 'text/html',
      _ => 'application/octet-stream',
    };
  }

  static VaultFileCategory _inferCategory(String filename, String mimeType) {
    final lower = filename.toLowerCase();
    final dotIndex = lower.lastIndexOf('.');
    final ext = (dotIndex >= 0 && dotIndex < lower.length - 1)
        ? lower.substring(dotIndex + 1)
        : '';

    const sourceExts = <String>{
      'dart',
      'py',
      'js',
      'ts',
      'tsx',
      'jsx',
      'rs',
      'go',
      'c',
      'cpp',
      'h',
      'hpp',
      'java',
      'kt',
      'swift',
      'sh',
      'json',
      'yaml',
      'yml',
      'toml',
      'xml',
      'sql',
    };
    const archiveExts = <String>{
      'zip',
      'tar',
      'gz',
      'tgz',
      'bz2',
      'xz',
      '7z',
      'rar',
      'bin',
      'iso',
    };
    const projectExts = <String>{
      'png',
      'jpg',
      'jpeg',
      'webp',
      'gif',
      'svg',
      'fig',
      'psd',
      'mp4',
      'mov',
    };

    if (sourceExts.contains(ext) || mimeType == 'text/x-source') {
      return VaultFileCategory.source;
    }
    if (archiveExts.contains(ext)) {
      return VaultFileCategory.archives;
    }
    if (projectExts.contains(ext) || mimeType.startsWith('image/')) {
      return VaultFileCategory.projects;
    }
    return VaultFileCategory.documents;
  }
}
