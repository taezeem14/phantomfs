import 'dart:typed_data';

import '../constants.dart';

/// Volume tier identity for multi-tier plausible deniability.
enum VolumeTier {
  /// Tier 0: Outer decoy volume.
  decoy(PhantomConstants.tier0DomainTag, 'Decoy Volume (Tier 0)'),

  /// Tier 1: Hidden inner volume coexisting inside the same container.
  hidden(PhantomConstants.tier1DomainTag, 'Hidden Volume (Tier 1)'),

  /// Duress tier: Unlocks a clean minimal decoy or triggers silent key wipe.
  duress(PhantomConstants.duressDomainTag, 'Duress Tier');

  const VolumeTier(this.defaultDomainTag, this.displayName);

  final String defaultDomainTag;
  final String displayName;
}

/// High-level semantic categories for workspace filtering.
enum VaultFileCategory {
  all,
  documents,
  projects,
  source,
  archives,
}

/// Entry type inside the Copy-on-Write encrypted mini-filesystem.
enum VaultEntryKind {
  file,
  directory,
}

/// Metadata record for a file or folder stored inside a mounted PhantomFS volume.
class VaultEntry {
  const VaultEntry({
    required this.id,
    required this.parentId,
    required this.name,
    required this.kind,
    required this.sizeBytes,
    required this.createdAtUtcMs,
    required this.modifiedAtUtcMs,
    required this.mimeType,
    required this.category,
    this.logicalBlocks = const <int>[],
  });

  final String id;
  final String parentId;
  final String name;
  final VaultEntryKind kind;
  final int sizeBytes;
  final int createdAtUtcMs;
  final int modifiedAtUtcMs;
  final String mimeType;
  final VaultFileCategory category;
  final List<int> logicalBlocks;

  bool get isDirectory => kind == VaultEntryKind.directory;
  bool get isFile => kind == VaultEntryKind.file;

  DateTime get createdAt =>
      DateTime.fromMillisecondsSinceEpoch(createdAtUtcMs, isUtc: true);

  DateTime get modifiedAt =>
      DateTime.fromMillisecondsSinceEpoch(modifiedAtUtcMs, isUtc: true);

  Map<String, Object?> toJson() => <String, Object?>{
        'id': id,
        'parentId': parentId,
        'name': name,
        'kind': kind.name,
        'sizeBytes': sizeBytes,
        'createdAtUtcMs': createdAtUtcMs,
        'modifiedAtUtcMs': modifiedAtUtcMs,
        'mimeType': mimeType,
        'category': category.name,
        'logicalBlocks': logicalBlocks,
      };

  static VaultEntry fromJson(Map<String, Object?> json) {
    final rawBlocks = json['logicalBlocks'];
    final blocks = rawBlocks is List<Object?>
        ? rawBlocks.whereType<int>().toList(growable: false)
        : const <int>[];
    return VaultEntry(
      id: json['id'] as String? ?? '',
      parentId: json['parentId'] as String? ?? 'root',
      name: json['name'] as String? ?? 'unnamed',
      kind: VaultEntryKind.values.firstWhere(
        (e) => e.name == json['kind'],
        orElse: () => VaultEntryKind.file,
      ),
      sizeBytes: json['sizeBytes'] as int? ?? 0,
      createdAtUtcMs: json['createdAtUtcMs'] as int? ?? 0,
      modifiedAtUtcMs: json['modifiedAtUtcMs'] as int? ?? 0,
      mimeType: json['mimeType'] as String? ?? 'application/octet-stream',
      category: VaultFileCategory.values.firstWhere(
        (e) => e.name == json['category'],
        orElse: () => VaultFileCategory.documents,
      ),
      logicalBlocks: blocks,
    );
  }
}

/// Real-time container allocation telemetry.
class StorageAllocation {
  const StorageAllocation({
    required this.totalSectors,
    required this.decoyUsedSectors,
    required this.hiddenUsedSectors,
    required this.sectorSizeBytes,
  });

  final int totalSectors;
  final int decoyUsedSectors;
  final int hiddenUsedSectors;
  final int sectorSizeBytes;

  int get unallocatedSectors {
    final rem = totalSectors - decoyUsedSectors - hiddenUsedSectors;
    return rem < 0 ? 0 : rem;
  }

  int get totalBytes => totalSectors * sectorSizeBytes;
  int get decoyUsedBytes => decoyUsedSectors * sectorSizeBytes;
  int get hiddenUsedBytes => hiddenUsedSectors * sectorSizeBytes;
  int get unallocatedBytes => unallocatedSectors * sectorSizeBytes;

  double get decoyFraction =>
      totalSectors == 0 ? 0 : decoyUsedSectors / totalSectors;
  double get hiddenFraction =>
      totalSectors == 0 ? 0 : hiddenUsedSectors / totalSectors;
  double get unallocatedFraction =>
      totalSectors == 0 ? 0 : unallocatedSectors / totalSectors;
}

/// Statistical randomness metrics for plausible deniability verification.
class EntropyReport {
  const EntropyReport({
    required this.shannonBitsPerByte,
    required this.chiSquareStatistic,
    required this.sampleByteCount,
    required this.histogram,
    required this.minByteCount,
    required this.maxByteCount,
  });

  /// Shannon entropy in bits/byte (ideal uniform random = 8.000).
  final double shannonBitsPerByte;

  /// Pearson Chi-Square statistic across 256 byte values (df = 255).
  final double chiSquareStatistic;

  /// Total bytes analyzed.
  final int sampleByteCount;

  /// 256-entry frequency histogram (0..255).
  final List<int> histogram;

  final int minByteCount;
  final int maxByteCount;

  /// True when container noise is indistinguishable from uniform CSPRNG.
  bool get passesDeniabilityThreshold => shannonBitsPerByte >= 7.99;
}

/// Ephemeral decrypted file payload held exclusively in volatile RAM.
///
/// MUST be disposed via [dispose] when leaving the viewer or sealing the vault.
class VolatileFileBuffer {
  VolatileFileBuffer({
    required this.entry,
    required this.bytes,
  });

  final VaultEntry entry;
  final Uint8List bytes;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  void dispose() {
    if (_disposed) return;
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = 0;
    }
    _disposed = true;
  }
}
