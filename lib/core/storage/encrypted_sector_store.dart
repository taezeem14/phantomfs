import 'dart:typed_data';

import '../constants.dart';
import '../crypto/crypto_engine.dart';
import '../crypto/key_derivation.dart';
import '../feistel/feistel_sector_mapper.dart';
import 'block_device.dart';

/// Authenticated per-sector AEAD storage layer combining Feistel dispersion
/// with XChaCha20-Poly1305 encryption.
///
/// Physical sector layout (4096 bytes):
/// `[16 B Poly1305 Tag | 4080 B XChaCha20 Ciphertext]`
class EncryptedSectorStore {
  EncryptedSectorStore({
    required BlockDevice device,
    required FeistelSectorMapper mapper,
    required VolumeKeyMaterial keys,
    required PhantomCryptoEngine crypto,
  }) : _device = device,
       _mapper = mapper,
       _keys = keys,
       _crypto = crypto;

  final BlockDevice _device;
  final FeistelSectorMapper _mapper;
  final VolumeKeyMaterial _keys;
  final PhantomCryptoEngine _crypto;

  /// Encrypts and writes [payload] (up to 4080 bytes) into logical block
  /// [logicalIndex], binding [logicalIndex] and [writeGeneration] in both the
  /// derived nonce and the 16-byte AEAD associated data.
  void writeLogicalBlock(
    int logicalIndex,
    Uint8List payload, {
    required int writeGeneration,
  }) {
    if (_keys.isDisposed) {
      throw StateError('VolumeKeyMaterial has been disposed');
    }
    if (payload.length > PhantomConstants.sectorPayloadBytes) {
      throw ArgumentError.value(
        payload.length,
        'payload',
        'Payload exceeds ${PhantomConstants.sectorPayloadBytes} bytes',
      );
    }

    final needsPadding = payload.length < PhantomConstants.sectorPayloadBytes;
    final plaintext = needsPadding
        ? Uint8List(PhantomConstants.sectorPayloadBytes)
        : payload;
    if (needsPadding) {
      plaintext.setRange(0, payload.length, payload);
      final padLen = PhantomConstants.sectorPayloadBytes - payload.length;
      final pad = _crypto.randomBytes(padLen);
      plaintext.setRange(payload.length, plaintext.length, pad);
    }

    final nonce = PhantomKeyDerivation.deriveSectorNonce(
      encryptionKey: _keys.encryptionKey,
      volumeEpoch: _keys.volumeEpoch,
      logicalBlockIndex: logicalIndex,
      writeGeneration: writeGeneration,
      crypto: _crypto,
    );
    final aad = _buildAssociatedData(logicalIndex, writeGeneration);

    try {
      final encrypted = _crypto.aeadEncrypt(
        plaintext: plaintext,
        key: _keys.encryptionKey,
        nonce: nonce,
        associatedData: aad,
      );

      final sector = Uint8List(PhantomConstants.sectorSize);
      sector.setRange(0, PhantomConstants.authTagBytes, encrypted.tag);
      sector.setRange(
        PhantomConstants.authTagBytes,
        PhantomConstants.sectorSize,
        encrypted.ciphertext,
      );

      final physicalSector = _mapper.logicalToPhysical(logicalIndex);
      _device.writeSector(physicalSector, sector);
    } finally {
      _crypto.secureZeroMemory(nonce);
      if (needsPadding) {
        _crypto.secureZeroMemory(plaintext);
      }
    }
  }

  /// Reads, authenticates, and decrypts the 4080-byte plaintext payload of
  /// logical block [logicalIndex].
  ///
  /// Throws [PhantomAuthException] on authentication tag mismatch.
  Uint8List readLogicalBlock(int logicalIndex, {required int writeGeneration}) {
    if (_keys.isDisposed) {
      throw StateError('VolumeKeyMaterial has been disposed');
    }

    final physicalSector = _mapper.logicalToPhysical(logicalIndex);
    final sector = _device.readSector(physicalSector);
    final tag = Uint8List.sublistView(sector, 0, PhantomConstants.authTagBytes);
    final ciphertext = Uint8List.sublistView(
      sector,
      PhantomConstants.authTagBytes,
      PhantomConstants.sectorSize,
    );

    final nonce = PhantomKeyDerivation.deriveSectorNonce(
      encryptionKey: _keys.encryptionKey,
      volumeEpoch: _keys.volumeEpoch,
      logicalBlockIndex: logicalIndex,
      writeGeneration: writeGeneration,
      crypto: _crypto,
    );
    final aad = _buildAssociatedData(logicalIndex, writeGeneration);

    try {
      return _crypto.aeadDecrypt(
        ciphertext: ciphertext,
        tag: tag,
        key: _keys.encryptionKey,
        nonce: nonce,
        associatedData: aad,
      );
    } finally {
      _crypto.secureZeroMemory(nonce);
    }
  }

  /// Overwrites the physical sector backing [logicalIndex] with 4096 bytes of
  /// fresh CSPRNG noise.
  void wipeLogicalBlockToNoise(int logicalIndex) {
    final physicalSector = _mapper.logicalToPhysical(logicalIndex);
    _device.writeSector(
      physicalSector,
      _crypto.randomBytes(PhantomConstants.sectorSize),
    );
  }

  Uint8List _buildAssociatedData(int logicalIndex, int writeGeneration) {
    final aad = Uint8List(16);
    final view = ByteData.sublistView(aad);
    view.setUint64(0, logicalIndex, Endian.little);
    view.setUint64(8, writeGeneration, Endian.little);
    return aad;
  }
}
