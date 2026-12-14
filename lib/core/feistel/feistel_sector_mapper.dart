import 'dart:typed_data';

import '../constants.dart';
import '../crypto/crypto_engine.dart';

/// Bijective 4-round balanced Feistel network with cycle-walking over
/// `[0, totalSectors)`.
///
/// Maps logical sector indices to uniformly dispersed physical sector indices
/// using $K_{\text{perm}}$ and keyed BLAKE2b-64 as the round PRF, ensuring
/// zero sequential clustering and complete statistical indistinguishability.
class FeistelSectorMapper {
  FeistelSectorMapper({
    required Uint8List permutationKey,
    required this.totalSectors,
    required PhantomCryptoEngine crypto,
  }) : _permutationKey = permutationKey,
       _crypto = crypto {
    if (permutationKey.length != PhantomConstants.keyBytes) {
      throw ArgumentError.value(
        permutationKey.length,
        'permutationKey',
        'Expected ${PhantomConstants.keyBytes} bytes',
      );
    }
    if (totalSectors < 2) {
      throw ArgumentError.value(
        totalSectors,
        'totalSectors',
        'Must be at least 2',
      );
    }

    var totalBits = 2;
    while ((1 << totalBits) < totalSectors) {
      totalBits += 2;
    }
    _halfBits = totalBits >> 1;
    _halfMask = (1 << _halfBits) - 1;
  }

  final Uint8List _permutationKey;
  final int totalSectors;
  final PhantomCryptoEngine _crypto;

  late final int _halfBits;
  late final int _halfMask;

  /// Physical sector index where logical block 0 (the encrypted superblock)
  /// resides.
  int get rootSuperblockSector => logicalToPhysical(0);

  /// Maps a logical sector index in `[0, totalSectors)` to its unique physical
  /// sector index.
  int logicalToPhysical(int logicalIndex) {
    RangeError.checkValueInInterval(
      logicalIndex,
      0,
      totalSectors - 1,
      'logicalIndex',
    );
    var current = _feistelForward(logicalIndex);
    while (current >= totalSectors) {
      current = _feistelForward(current);
    }
    return current;
  }

  /// Exact inverse permutation mapping a physical sector index in
  /// `[0, totalSectors)` back to its logical sector index.
  int physicalToLogical(int physicalIndex) {
    RangeError.checkValueInInterval(
      physicalIndex,
      0,
      totalSectors - 1,
      'physicalIndex',
    );
    var current = _feistelInverse(physicalIndex);
    while (current >= totalSectors) {
      current = _feistelInverse(current);
    }
    return current;
  }

  int _feistelForward(int value) {
    var left = (value >>> _halfBits) & _halfMask;
    var right = value & _halfMask;

    for (var round = 0; round < PhantomConstants.feistelRounds; round++) {
      final nextLeft = right;
      final nextRight = left ^ _roundFunction(round, right);
      left = nextLeft;
      right = nextRight;
    }

    return (left << _halfBits) | right;
  }

  int _feistelInverse(int value) {
    var left = (value >>> _halfBits) & _halfMask;
    var right = value & _halfMask;

    for (var round = PhantomConstants.feistelRounds - 1; round >= 0; round--) {
      final prevRight = left;
      final prevLeft = right ^ _roundFunction(round, left);
      left = prevLeft;
      right = prevRight;
    }

    return (left << _halfBits) | right;
  }

  int _roundFunction(int round, int rightHalf) {
    final input = Uint8List(5);
    input[0] = round & 0xFF;
    input[1] = rightHalf & 0xFF;
    input[2] = (rightHalf >>> 8) & 0xFF;
    input[3] = (rightHalf >>> 16) & 0xFF;
    input[4] = (rightHalf >>> 24) & 0xFF;

    final digest = _crypto.blake2b(input, outLen: 8, key: _permutationKey);
    final view = ByteData.sublistView(digest);
    return view.getUint32(0, Endian.little) & _halfMask;
  }
}
