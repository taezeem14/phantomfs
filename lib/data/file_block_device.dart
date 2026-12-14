import 'dart:io';
import 'dart:typed_data';

import '../core/constants.dart';
import '../core/crypto/crypto_engine.dart';
import '../core/storage/block_device.dart';

/// Persistent raw-file implementation of [BlockDevice].
///
/// Backed by a `dart:io` [RandomAccessFile] over a fixed-size binary container
/// with zero headers, magic bytes, or plaintext metadata. Newly created or
/// size-mismatched containers are completely overwritten with uniform CSPRNG
/// noise prior to first mount.
class FileBlockDevice implements BlockDevice {
  FileBlockDevice._({
    required this.path,
    required this.totalSectors,
    required RandomAccessFile raf,
  }) : _raf = raf;

  /// Number of sectors filled per CSPRNG write batch (64 KiB).
  static const int _initChunkSectors = 16;

  /// Absolute filesystem path to the underlying container `.bin` file.
  final String path;

  @override
  final int totalSectors;

  final RandomAccessFile _raf;
  bool _isClosed = false;

  @override
  int get sectorSize => PhantomConstants.sectorSize;

  /// Whether [close] has been invoked on this device handle.
  bool get isClosed => _isClosed;

  /// Opens an existing fixed-size container at [path], or creates and fills a
  /// new container entirely with CSPRNG bytes if it does not exist or has an
  /// unexpected byte length.
  static FileBlockDevice openOrCreate({
    required String path,
    required int totalSectors,
    required PhantomCryptoEngine crypto,
  }) {
    if (totalSectors < PhantomConstants.minContainerSectors) {
      throw ArgumentError.value(
        totalSectors,
        'totalSectors',
        'Container must have at least '
            '${PhantomConstants.minContainerSectors} sectors.',
      );
    }

    final file = File(path);
    final expectedBytes = totalSectors * PhantomConstants.sectorSize;
    final needsInitialization =
        !file.existsSync() || file.lengthSync() != expectedBytes;

    if (needsInitialization) {
      file.parent.createSync(recursive: true);
      final initRaf = file.openSync(mode: FileMode.writeOnly);
      try {
        const chunkBytes = _initChunkSectors * PhantomConstants.sectorSize;
        var remaining = expectedBytes;
        while (remaining > 0) {
          final writeLen = remaining < chunkBytes ? remaining : chunkBytes;
          final noise = crypto.randomBytes(writeLen);
          initRaf.writeFromSync(noise);
          remaining -= writeLen;
        }
        initRaf.flushSync();
      } finally {
        initRaf.closeSync();
      }
    }

    // `FileMode.append` opens an existing file for random-access read/write
    // without truncating existing ciphertext sectors.
    final raf = file.openSync(mode: FileMode.append);
    return FileBlockDevice._(path: path, totalSectors: totalSectors, raf: raf);
  }

  @override
  Uint8List readSector(int physicalSector) {
    _ensureOpen();
    _validateSectorIndex(physicalSector);

    final offset = physicalSector * sectorSize;
    _raf.setPositionSync(offset);

    final buffer = Uint8List(sectorSize);
    _readExact(buffer, sectorSize);
    return buffer;
  }

  @override
  void writeSector(int physicalSector, Uint8List data) {
    _ensureOpen();
    _validateSectorIndex(physicalSector);

    if (data.length != sectorSize) {
      throw ArgumentError.value(
        data.length,
        'data.length',
        'Sector payload must be exactly $sectorSize bytes.',
      );
    }

    final offset = physicalSector * sectorSize;
    _raf.setPositionSync(offset);
    _raf.writeFromSync(data);
  }

  @override
  void flush() {
    _ensureOpen();
    _raf.flushSync();
  }

  @override
  Uint8List readRawSample({int maxBytes = 262144}) {
    _ensureOpen();
    if (maxBytes <= 0) {
      return Uint8List(0);
    }

    final totalBytes = totalSectors * sectorSize;
    final sampleLength = maxBytes < totalBytes ? maxBytes : totalBytes;
    _raf.setPositionSync(0);

    final buffer = Uint8List(sampleLength);
    _readExact(buffer, sampleLength);
    return buffer;
  }

  /// Flushes pending writes and releases the underlying OS file descriptor.
  void close() {
    if (_isClosed) return;
    _isClosed = true;
    try {
      _raf.flushSync();
    } finally {
      _raf.closeSync();
    }
  }

  void _ensureOpen() {
    if (_isClosed) {
      throw StateError('FileBlockDevice for "$path" is already closed.');
    }
  }

  void _validateSectorIndex(int physicalSector) {
    if (physicalSector < 0 || physicalSector >= totalSectors) {
      throw RangeError.range(
        physicalSector,
        0,
        totalSectors - 1,
        'physicalSector',
      );
    }
  }

  void _readExact(Uint8List target, int expectedBytes) {
    var totalRead = 0;
    while (totalRead < expectedBytes) {
      final read = _raf.readIntoSync(target, totalRead, expectedBytes);
      if (read <= 0) {
        throw FileSystemException(
          'Unexpected EOF reading container ($totalRead/$expectedBytes bytes).',
          path,
        );
      }
      totalRead += read;
    }
  }
}
