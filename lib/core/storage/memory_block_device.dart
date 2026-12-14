import 'dart:typed_data';

import '../constants.dart';
import '../crypto/crypto_engine.dart';
import 'block_device.dart';

/// Pure-Dart in-memory sector-addressable [BlockDevice] implementation.
class MemoryBlockDevice implements BlockDevice {
  /// Allocates a container of [totalSectors] physical sectors filled with
  /// uniform CSPRNG noise.
  MemoryBlockDevice.initializeCsprng({
    required int totalSectors,
    required PhantomCryptoEngine crypto,
  }) : _rawBytes = _allocateCsprng(totalSectors, crypto);

  /// Wraps an existing raw container byte buffer whose length is a positive
  /// multiple of [PhantomConstants.sectorSize].
  MemoryBlockDevice.fromBytes(Uint8List rawBytes) : _rawBytes = rawBytes {
    if (rawBytes.isEmpty ||
        rawBytes.length % PhantomConstants.sectorSize != 0) {
      throw ArgumentError.value(
        rawBytes.length,
        'rawBytes',
        'Length must be a positive multiple of ${PhantomConstants.sectorSize}',
      );
    }
  }

  static Uint8List _allocateCsprng(
    int totalSectors,
    PhantomCryptoEngine crypto,
  ) {
    if (totalSectors < 2) {
      throw ArgumentError.value(
        totalSectors,
        'totalSectors',
        'Must be at least 2 sectors',
      );
    }
    return crypto.randomBytes(totalSectors * PhantomConstants.sectorSize);
  }

  final Uint8List _rawBytes;

  /// Direct backing buffer for the container.
  Uint8List get rawBytes => _rawBytes;

  @override
  int get totalSectors => _rawBytes.length ~/ PhantomConstants.sectorSize;

  @override
  int get sectorSize => PhantomConstants.sectorSize;

  @override
  Uint8List readSector(int physicalSector) {
    RangeError.checkValueInInterval(
      physicalSector,
      0,
      totalSectors - 1,
      'physicalSector',
    );
    final start = physicalSector * PhantomConstants.sectorSize;
    return _rawBytes.sublist(start, start + PhantomConstants.sectorSize);
  }

  @override
  void writeSector(int physicalSector, Uint8List data) {
    RangeError.checkValueInInterval(
      physicalSector,
      0,
      totalSectors - 1,
      'physicalSector',
    );
    if (data.length != PhantomConstants.sectorSize) {
      throw ArgumentError.value(
        data.length,
        'data',
        'Sector write must be exactly ${PhantomConstants.sectorSize} bytes',
      );
    }
    final start = physicalSector * PhantomConstants.sectorSize;
    _rawBytes.setRange(start, start + PhantomConstants.sectorSize, data);
  }

  @override
  void flush() {
    // In-memory backing buffer requires no OS flush.
  }

  @override
  Uint8List readRawSample({int maxBytes = 262144}) {
    if (maxBytes <= 0) {
      return Uint8List(0);
    }
    final sampleLength = maxBytes < _rawBytes.length
        ? maxBytes
        : _rawBytes.length;
    return _rawBytes.sublist(0, sampleLength);
  }
}
