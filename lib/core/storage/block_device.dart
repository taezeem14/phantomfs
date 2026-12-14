import 'dart:typed_data';

import '../constants.dart';

/// Pure-Dart sector-addressable raw container abstraction.
///
/// Implementations may be in-memory (for tests and simulations) or backed by a
/// local `RandomAccessFile` on Android (in `lib/data/`).
abstract class BlockDevice {
  /// Total number of physical 4096-byte sectors in the container.
  int get totalSectors;

  /// Fixed sector size in bytes (always 4096).
  int get sectorSize => PhantomConstants.sectorSize;

  /// Reads exactly [sectorSize] bytes from physical sector [physicalSector].
  Uint8List readSector(int physicalSector);

  /// Writes exactly [sectorSize] bytes to physical sector [physicalSector].
  void writeSector(int physicalSector, Uint8List data);

  /// Flushes pending writes to persistent storage if applicable.
  void flush();

  /// Returns a contiguous sample of up to [maxBytes] raw container bytes for
  /// Shannon entropy and Chi-Square deniability inspection.
  Uint8List readRawSample({int maxBytes = 262144});
}
