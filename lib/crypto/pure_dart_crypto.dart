import 'dart:math';
import 'dart:typed_data';

import '../core/constants.dart';
import '../core/crypto/crypto_engine.dart';

/// Standards-compliant pure-Dart implementation of [PhantomCryptoEngine].
///
/// Implements:
/// - **BLAKE2b** (RFC 7693)
/// - **ChaCha20 / HChaCha20 / Poly1305 / XChaCha20-Poly1305 IETF**
///   (RFC 8439 + draft-irtf-cfrg-xchacha-03)
/// - **Argon2id v1.3** (RFC 9106)
/// - `Random.secure()` CSPRNG
class DartCryptoEngine extends PhantomCryptoEngine {
  DartCryptoEngine({Random? secureRandom})
    : _random = secureRandom ?? Random.secure();

  final Random _random;

  static const int _signBit64 = -9223372036854775808; // 0x8000000000000000

  static final Int64List _blake2bIv = Int64List.fromList(<int>[
    0x6a09e667f3bcc908,
    0xbb67ae8584caa73b,
    0x3c6ef372fe94f82b,
    0xa54ff53a5f1d36f1,
    0x510e527fade682d1,
    0x9b05688c2b3e6c1f,
    0x1f83d9abfb41bd6b,
    0x5be0cd19137e2179,
  ]);

  static const List<List<int>> _blake2bSigma = <List<int>>[
    <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15],
    <int>[14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
    <int>[11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4],
    <int>[7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
    <int>[9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13],
    <int>[2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
    <int>[12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11],
    <int>[13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
    <int>[6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5],
    <int>[10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0],
  ];

  @override
  Uint8List randomBytes(int length) {
    if (length < 0) {
      throw ArgumentError.value(length, 'length', 'Must be non-negative');
    }
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _random.nextInt(256);
    }
    return out;
  }

  @override
  Uint8List blake2b(Uint8List message, {int outLen = 32, Uint8List? key}) {
    if (outLen < 1 || outLen > 64) {
      throw RangeError.range(outLen, 1, 64, 'outLen');
    }
    final keyLen = key?.length ?? 0;
    if (keyLen > 64) {
      throw RangeError.range(keyLen, 0, 64, 'key.length');
    }

    final h = Int64List.fromList(_blake2bIv);
    h[0] ^= 0x01010000 ^ (keyLen << 8) ^ outLen;

    final block = Uint8List(128);
    final m = Int64List(16);
    final v = Int64List(16);

    var bufLen = 0;
    var t0 = 0;
    var t1 = 0;

    if (key != null && keyLen > 0) {
      block.setRange(0, keyLen, key);
      bufLen = 128;
    }

    var offset = 0;
    while (offset < message.length) {
      if (bufLen == 128) {
        final prev = t0;
        t0 = t0 + 128;
        if ((t0 ^ _signBit64) < (prev ^ _signBit64)) {
          t1 += 1;
        }
        _blake2bCompress(h, block, t0, t1, false, m, v);
        bufLen = 0;
      }

      final space = 128 - bufLen;
      final remaining = message.length - offset;
      final take = remaining < space ? remaining : space;
      block.setRange(bufLen, bufLen + take, message, offset);
      bufLen += take;
      offset += take;
    }

    final prev = t0;
    t0 = t0 + bufLen;
    if ((t0 ^ _signBit64) < (prev ^ _signBit64)) {
      t1 += 1;
    }
    for (var i = bufLen; i < 128; i++) {
      block[i] = 0;
    }
    _blake2bCompress(h, block, t0, t1, true, m, v);

    final fullOut = Uint8List(64);
    final view = ByteData.sublistView(fullOut);
    for (var i = 0; i < 8; i++) {
      view.setInt64(i * 8, h[i], Endian.little);
    }

    return fullOut.sublist(0, outLen);
  }

  @override
  AeadCiphertext aeadEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List nonce,
    Uint8List? associatedData,
  }) {
    _validateAeadInputs(key: key, nonce: nonce);
    final aad = associatedData ?? Uint8List(0);

    final subkey = _hChaCha20(key, Uint8List.sublistView(nonce, 0, 16));
    final chachaNonce = _buildIetfNonce(nonce);
    final otk = Uint8List(64);
    try {
      _chaCha20Block(subkey, 0, chachaNonce, otk);
      final polyKey = Uint8List.sublistView(otk, 0, 32);

      final ciphertext = _chaCha20Xor(subkey, 1, chachaNonce, plaintext);
      final tag = _poly1305AeadTag(polyKey, aad, ciphertext);

      return AeadCiphertext(tag: tag, ciphertext: ciphertext);
    } finally {
      secureZeroMemory(subkey);
      secureZeroMemory(otk);
    }
  }

  @override
  Uint8List aeadDecrypt({
    required Uint8List ciphertext,
    required Uint8List tag,
    required Uint8List key,
    required Uint8List nonce,
    Uint8List? associatedData,
  }) {
    _validateAeadInputs(key: key, nonce: nonce);
    if (tag.length != PhantomConstants.authTagBytes) {
      throw ArgumentError.value(
        tag.length,
        'tag',
        'Expected ${PhantomConstants.authTagBytes} bytes',
      );
    }
    final aad = associatedData ?? Uint8List(0);

    final subkey = _hChaCha20(key, Uint8List.sublistView(nonce, 0, 16));
    final chachaNonce = _buildIetfNonce(nonce);
    final otk = Uint8List(64);
    try {
      _chaCha20Block(subkey, 0, chachaNonce, otk);
      final polyKey = Uint8List.sublistView(otk, 0, 32);

      final expectedTag = _poly1305AeadTag(polyKey, aad, ciphertext);
      if (!_constantTimeEquals(expectedTag, tag)) {
        throw const PhantomAuthException(
          'XChaCha20-Poly1305 authentication tag mismatch',
        );
      }

      return _chaCha20Xor(subkey, 1, chachaNonce, ciphertext);
    } finally {
      secureZeroMemory(subkey);
      secureZeroMemory(otk);
    }
  }

  @override
  Uint8List argon2id({
    required Uint8List passphraseBytes,
    required Uint8List salt,
    required int outLen,
    KdfParams params = const KdfParams(),
  }) {
    if (outLen < 4) {
      throw ArgumentError.value(outLen, 'outLen', 'Must be at least 4 bytes');
    }
    if (salt.length < 8) {
      throw ArgumentError.value(
        salt.length,
        'salt',
        'Must be at least 8 bytes',
      );
    }
    if (params.parallelism < 1) {
      throw ArgumentError.value(
        params.parallelism,
        'params.parallelism',
        'Must be >= 1',
      );
    }
    if (params.iterations < 1) {
      throw ArgumentError.value(
        params.iterations,
        'params.iterations',
        'Must be >= 1',
      );
    }

    const argon2Version = 0x13;
    const argon2TypeId = 2;
    const syncPoints = 4;

    final lanes = params.parallelism;
    final minBlocks = 8 * lanes;
    final requestedMem = params.memoryKiB < minBlocks
        ? minBlocks
        : params.memoryKiB;
    final segmentLength = requestedMem ~/ (syncPoints * lanes);
    final laneLength = segmentLength * syncPoints;
    final memoryBlocks = laneLength * lanes;
    final passes = params.iterations;

    // Step 1: Compute H0 (64 bytes).
    final h0Input = Uint8List(
      6 * 4 + 4 + passphraseBytes.length + 4 + salt.length + 4 + 4,
    );
    final h0View = ByteData.sublistView(h0Input);
    var pos = 0;
    h0View.setUint32(pos, lanes, Endian.little);
    pos += 4;
    h0View.setUint32(pos, outLen, Endian.little);
    pos += 4;
    h0View.setUint32(pos, params.memoryKiB, Endian.little);
    pos += 4;
    h0View.setUint32(pos, passes, Endian.little);
    pos += 4;
    h0View.setUint32(pos, argon2Version, Endian.little);
    pos += 4;
    h0View.setUint32(pos, argon2TypeId, Endian.little);
    pos += 4;
    h0View.setUint32(pos, passphraseBytes.length, Endian.little);
    pos += 4;
    h0Input.setRange(pos, pos + passphraseBytes.length, passphraseBytes);
    pos += passphraseBytes.length;
    h0View.setUint32(pos, salt.length, Endian.little);
    pos += 4;
    h0Input.setRange(pos, pos + salt.length, salt);
    pos += salt.length;
    h0View.setUint32(pos, 0, Endian.little); // secret length = 0
    pos += 4;
    h0View.setUint32(pos, 0, Endian.little); // associated data length = 0

    final h0 = blake2b(h0Input, outLen: 64);
    secureZeroMemory(h0Input);

    // Flat memory matrix: memoryBlocks * 128 64-bit words (1024 bytes/block).
    final memory = Int64List(memoryBlocks * 128);
    final tmpR = Int64List(128);
    final tmpZ = Int64List(128);
    final zeroBlock = Int64List(128);
    final inputBlock = Int64List(128);
    final addressBlock = Int64List(128);
    final tmpAddr = Int64List(128);

    try {
      // Step 2: Initialize first two blocks in every lane.
      final seedBuf = Uint8List(72);
      seedBuf.setRange(0, 64, h0);
      final seedView = ByteData.sublistView(seedBuf);
      for (var lane = 0; lane < lanes; lane++) {
        seedView.setUint32(68, lane, Endian.little);

        seedView.setUint32(64, 0, Endian.little);
        final block0 = _argon2VariableHash(seedBuf, 1024);
        _bytesToWords(block0, memory, (lane * laneLength) * 128);

        seedView.setUint32(64, 1, Endian.little);
        final block1 = _argon2VariableHash(seedBuf, 1024);
        _bytesToWords(block1, memory, (lane * laneLength + 1) * 128);
      }
      secureZeroMemory(seedBuf);
      secureZeroMemory(h0);

      // Step 3: Fill segments across passes and sync points.
      for (var pass = 0; pass < passes; pass++) {
        for (var slice = 0; slice < syncPoints; slice++) {
          final dataIndependent = pass == 0 && slice < 2;

          for (var lane = 0; lane < lanes; lane++) {
            if (dataIndependent) {
              inputBlock.fillRange(0, 128, 0);
              inputBlock[0] = pass;
              inputBlock[1] = lane;
              inputBlock[2] = slice;
              inputBlock[3] = memoryBlocks;
              inputBlock[4] = passes;
              inputBlock[5] = argon2TypeId;
              inputBlock[6] = 0;
              if (pass == 0 && slice == 0) {
                _argon2NextAddresses(
                  inputBlock: inputBlock,
                  addressBlock: addressBlock,
                  zeroBlock: zeroBlock,
                  tmpAddr: tmpAddr,
                  tmpR: tmpR,
                  tmpZ: tmpZ,
                );
              }
            }

            final startingIndex = (pass == 0 && slice == 0) ? 2 : 0;
            var currOffset =
                lane * laneLength + slice * segmentLength + startingIndex;
            var prevOffset = (currOffset % laneLength == 0)
                ? currOffset + laneLength - 1
                : currOffset - 1;

            for (var index = startingIndex; index < segmentLength; index++) {
              if (currOffset % laneLength == 1) {
                prevOffset = currOffset - 1;
              }

              int pseudoRand;
              if (dataIndependent) {
                if (index % 128 == 0) {
                  _argon2NextAddresses(
                    inputBlock: inputBlock,
                    addressBlock: addressBlock,
                    zeroBlock: zeroBlock,
                    tmpAddr: tmpAddr,
                    tmpR: tmpR,
                    tmpZ: tmpZ,
                  );
                }
                pseudoRand = addressBlock[index % 128];
              } else {
                pseudoRand = memory[prevOffset * 128];
              }

              final j1 = pseudoRand & 0xFFFFFFFF;
              final j2 = (pseudoRand >>> 32) & 0xFFFFFFFF;

              final refLane = (pass == 0 && slice == 0) ? lane : (j2 % lanes);

              int refAreaSize;
              if (pass == 0) {
                if (slice == 0) {
                  refAreaSize = index - 1;
                } else if (refLane == lane) {
                  refAreaSize = slice * segmentLength + index - 1;
                } else {
                  refAreaSize = slice * segmentLength + (index == 0 ? -1 : 0);
                }
              } else {
                if (refLane == lane) {
                  refAreaSize = laneLength - segmentLength + index - 1;
                } else {
                  refAreaSize =
                      laneLength - segmentLength + (index == 0 ? -1 : 0);
                }
              }

              final x = (j1 * j1) >>> 32;
              final y = (refAreaSize * x) >>> 32;
              final relativePos = refAreaSize - 1 - y;

              final startPos = (pass != 0 && slice != syncPoints - 1)
                  ? (slice + 1) * segmentLength
                  : 0;
              final refIndex = (startPos + relativePos) % laneLength;
              final refOffset = refLane * laneLength + refIndex;

              _argon2Compress(
                memory: memory,
                xWordOffset: prevOffset * 128,
                yWordOffset: refOffset * 128,
                outWordOffset: currOffset * 128,
                xorOutput: pass > 0,
                tmpR: tmpR,
                tmpZ: tmpZ,
              );

              currOffset += 1;
              prevOffset = currOffset - 1;
            }
          }
        }
      }

      // Step 4: Finalize by XORing the last block of every lane.
      final finalWords = Int64List(128);
      for (var lane = 0; lane < lanes; lane++) {
        final lastBlockWordOffset = (lane * laneLength + laneLength - 1) * 128;
        for (var i = 0; i < 128; i++) {
          finalWords[i] ^= memory[lastBlockWordOffset + i];
        }
      }

      final finalBytes = Uint8List(1024);
      final finalView = ByteData.sublistView(finalBytes);
      for (var i = 0; i < 128; i++) {
        finalView.setInt64(i * 8, finalWords[i], Endian.little);
      }

      final digest = _argon2VariableHash(finalBytes, outLen);
      secureZeroMemory(finalBytes);
      finalWords.fillRange(0, 128, 0);
      return digest;
    } finally {
      memory.fillRange(0, memory.length, 0);
      tmpR.fillRange(0, 128, 0);
      tmpZ.fillRange(0, 128, 0);
      inputBlock.fillRange(0, 128, 0);
      addressBlock.fillRange(0, 128, 0);
      tmpAddr.fillRange(0, 128, 0);
    }
  }

  @override
  void secureZeroMemory(Uint8List buffer) => zeroizeBytes(buffer);

  // ---------------------------------------------------------------------------
  // BLAKE2b internals (RFC 7693)
  // ---------------------------------------------------------------------------

  static int _rotr64(int x, int n) => (x >>> n) | (x << (64 - n));

  static void _blake2bG(Int64List v, int a, int b, int c, int d, int x, int y) {
    v[a] = v[a] + v[b] + x;
    v[d] = _rotr64(v[d] ^ v[a], 32);
    v[c] = v[c] + v[d];
    v[b] = _rotr64(v[b] ^ v[c], 24);
    v[a] = v[a] + v[b] + y;
    v[d] = _rotr64(v[d] ^ v[a], 16);
    v[c] = v[c] + v[d];
    v[b] = _rotr64(v[b] ^ v[c], 63);
  }

  static void _blake2bCompress(
    Int64List h,
    Uint8List block,
    int t0,
    int t1,
    bool last,
    Int64List m,
    Int64List v,
  ) {
    final view = ByteData.sublistView(block);
    for (var i = 0; i < 16; i++) {
      m[i] = view.getInt64(i * 8, Endian.little);
    }

    for (var i = 0; i < 8; i++) {
      v[i] = h[i];
      v[i + 8] = _blake2bIv[i];
    }
    v[12] ^= t0;
    v[13] ^= t1;
    if (last) {
      v[14] = ~v[14];
    }

    for (var round = 0; round < 12; round++) {
      final s = _blake2bSigma[round % 10];
      _blake2bG(v, 0, 4, 8, 12, m[s[0]], m[s[1]]);
      _blake2bG(v, 1, 5, 9, 13, m[s[2]], m[s[3]]);
      _blake2bG(v, 2, 6, 10, 14, m[s[4]], m[s[5]]);
      _blake2bG(v, 3, 7, 11, 15, m[s[6]], m[s[7]]);

      _blake2bG(v, 0, 5, 10, 15, m[s[8]], m[s[9]]);
      _blake2bG(v, 1, 6, 11, 12, m[s[10]], m[s[11]]);
      _blake2bG(v, 2, 7, 8, 13, m[s[12]], m[s[13]]);
      _blake2bG(v, 3, 4, 9, 14, m[s[14]], m[s[15]]);
    }

    for (var i = 0; i < 8; i++) {
      h[i] ^= v[i] ^ v[i + 8];
    }
  }

  // ---------------------------------------------------------------------------
  // ChaCha20 / HChaCha20 / Poly1305 internals (RFC 8439 + draft-xchacha-03)
  // ---------------------------------------------------------------------------

  static void _validateAeadInputs({
    required Uint8List key,
    required Uint8List nonce,
  }) {
    if (key.length != PhantomConstants.keyBytes) {
      throw ArgumentError.value(
        key.length,
        'key',
        'Expected ${PhantomConstants.keyBytes} bytes',
      );
    }
    if (nonce.length != PhantomConstants.nonceBytes) {
      throw ArgumentError.value(
        nonce.length,
        'nonce',
        'Expected ${PhantomConstants.nonceBytes} bytes',
      );
    }
  }

  static int _rotl32(int x, int n) =>
      ((x << n) | (x >>> (32 - n))) & 0xFFFFFFFF;

  static int _readU32Le(Uint8List buf, int offset) =>
      (buf[offset] & 0xFF) |
      ((buf[offset + 1] & 0xFF) << 8) |
      ((buf[offset + 2] & 0xFF) << 16) |
      ((buf[offset + 3] & 0xFF) << 24);

  static void _writeU32Le(Uint8List buf, int offset, int value) {
    buf[offset] = value & 0xFF;
    buf[offset + 1] = (value >>> 8) & 0xFF;
    buf[offset + 2] = (value >>> 16) & 0xFF;
    buf[offset + 3] = (value >>> 24) & 0xFF;
  }

  static void _quarterRound(Uint32List s, int a, int b, int c, int d) {
    var sa = s[a];
    var sb = s[b];
    var sc = s[c];
    var sd = s[d];

    sa = (sa + sb) & 0xFFFFFFFF;
    sd = _rotl32(sd ^ sa, 16);
    sc = (sc + sd) & 0xFFFFFFFF;
    sb = _rotl32(sb ^ sc, 12);
    sa = (sa + sb) & 0xFFFFFFFF;
    sd = _rotl32(sd ^ sa, 8);
    sc = (sc + sd) & 0xFFFFFFFF;
    sb = _rotl32(sb ^ sc, 7);

    s[a] = sa;
    s[b] = sb;
    s[c] = sc;
    s[d] = sd;
  }

  static Uint8List _hChaCha20(Uint8List key, Uint8List nonce16) {
    final s = Uint32List(16);
    s[0] = 0x61707865;
    s[1] = 0x3320646e;
    s[2] = 0x79622d32;
    s[3] = 0x6b206574;
    for (var i = 0; i < 8; i++) {
      s[4 + i] = _readU32Le(key, i * 4);
    }
    for (var i = 0; i < 4; i++) {
      s[12 + i] = _readU32Le(nonce16, i * 4);
    }

    for (var i = 0; i < 10; i++) {
      _quarterRound(s, 0, 4, 8, 12);
      _quarterRound(s, 1, 5, 9, 13);
      _quarterRound(s, 2, 6, 10, 14);
      _quarterRound(s, 3, 7, 11, 15);
      _quarterRound(s, 0, 5, 10, 15);
      _quarterRound(s, 1, 6, 11, 12);
      _quarterRound(s, 2, 7, 8, 13);
      _quarterRound(s, 3, 4, 9, 14);
    }

    final out = Uint8List(32);
    for (var i = 0; i < 4; i++) {
      _writeU32Le(out, i * 4, s[i]);
      _writeU32Le(out, 16 + i * 4, s[12 + i]);
    }
    return out;
  }

  static Uint8List _buildIetfNonce(Uint8List xNonce24) {
    final ietfNonce = Uint8List(12);
    ietfNonce.setRange(4, 12, xNonce24, 16);
    return ietfNonce;
  }

  static void _chaCha20Block(
    Uint8List key,
    int counter,
    Uint8List nonce12,
    Uint8List out64,
  ) {
    final init = Uint32List(16);
    init[0] = 0x61707865;
    init[1] = 0x3320646e;
    init[2] = 0x79622d32;
    init[3] = 0x6b206574;
    for (var i = 0; i < 8; i++) {
      init[4 + i] = _readU32Le(key, i * 4);
    }
    init[12] = counter & 0xFFFFFFFF;
    init[13] = _readU32Le(nonce12, 0);
    init[14] = _readU32Le(nonce12, 4);
    init[15] = _readU32Le(nonce12, 8);

    final working = Uint32List.fromList(init);
    for (var i = 0; i < 10; i++) {
      _quarterRound(working, 0, 4, 8, 12);
      _quarterRound(working, 1, 5, 9, 13);
      _quarterRound(working, 2, 6, 10, 14);
      _quarterRound(working, 3, 7, 11, 15);
      _quarterRound(working, 0, 5, 10, 15);
      _quarterRound(working, 1, 6, 11, 12);
      _quarterRound(working, 2, 7, 8, 13);
      _quarterRound(working, 3, 4, 9, 14);
    }

    for (var i = 0; i < 16; i++) {
      _writeU32Le(out64, i * 4, (working[i] + init[i]) & 0xFFFFFFFF);
    }
  }

  static Uint8List _chaCha20Xor(
    Uint8List key,
    int initialCounter,
    Uint8List nonce12,
    Uint8List input,
  ) {
    final out = Uint8List(input.length);
    final keystream = Uint8List(64);
    var counter = initialCounter;
    var offset = 0;

    while (offset < input.length) {
      _chaCha20Block(key, counter, nonce12, keystream);
      counter = (counter + 1) & 0xFFFFFFFF;
      final remaining = input.length - offset;
      final chunk = remaining < 64 ? remaining : 64;
      for (var i = 0; i < chunk; i++) {
        out[offset + i] = input[offset + i] ^ keystream[i];
      }
      offset += chunk;
    }

    zeroizeBytes(keystream);
    return out;
  }

  static Uint8List _poly1305AeadTag(
    Uint8List otk32,
    Uint8List aad,
    Uint8List ciphertext,
  ) {
    final aadPad = (16 - (aad.length % 16)) % 16;
    final ctPad = (16 - (ciphertext.length % 16)) % 16;
    final macInputLen = aad.length + aadPad + ciphertext.length + ctPad + 16;
    final macInput = Uint8List(macInputLen);

    var offset = 0;
    macInput.setRange(offset, offset + aad.length, aad);
    offset += aad.length + aadPad;
    macInput.setRange(offset, offset + ciphertext.length, ciphertext);
    offset += ciphertext.length + ctPad;

    final lengths = ByteData.sublistView(macInput, offset, offset + 16);
    lengths.setUint64(0, aad.length, Endian.little);
    lengths.setUint64(8, ciphertext.length, Endian.little);

    return _poly1305Mac(otk32, macInput);
  }

  static Uint8List _poly1305Mac(Uint8List otk32, Uint8List message) {
    // Clamp r according to RFC 8439 section 2.5.
    final rBytes = Uint8List.fromList(otk32.sublist(0, 16));
    rBytes[3] &= 15;
    rBytes[7] &= 15;
    rBytes[11] &= 15;
    rBytes[15] &= 15;
    rBytes[4] &= 252;
    rBytes[8] &= 252;
    rBytes[12] &= 252;

    final rt0 = _readU32Le(rBytes, 0);
    final rt1 = _readU32Le(rBytes, 4);
    final rt2 = _readU32Le(rBytes, 8);
    final rt3 = _readU32Le(rBytes, 12);

    final r0 = rt0 & 0x3FFFFFF;
    final r1 = ((rt0 >>> 26) | (rt1 << 6)) & 0x3FFFFFF;
    final r2 = ((rt1 >>> 20) | (rt2 << 12)) & 0x3FFFFFF;
    final r3 = ((rt2 >>> 14) | (rt3 << 18)) & 0x3FFFFFF;
    final r4 = (rt3 >>> 8) & 0x3FFFFFF;

    final s1 = r1 * 5;
    final s2 = r2 * 5;
    final s3 = r3 * 5;
    final s4 = r4 * 5;

    var h0 = 0;
    var h1 = 0;
    var h2 = 0;
    var h3 = 0;
    var h4 = 0;

    final blk = Uint8List(17);
    var offset = 0;
    while (offset < message.length) {
      final remaining = message.length - offset;
      final take = remaining < 16 ? remaining : 16;
      for (var i = 0; i < 17; i++) {
        blk[i] = 0;
      }
      blk.setRange(0, take, message, offset);
      blk[take] = 1;
      offset += take;

      final b0 = _readU32Le(blk, 0);
      final b1 = _readU32Le(blk, 4);
      final b2 = _readU32Le(blk, 8);
      final b3 = _readU32Le(blk, 12);
      final b4 = blk[16];

      h0 += b0 & 0x3FFFFFF;
      h1 += ((b0 >>> 26) | (b1 << 6)) & 0x3FFFFFF;
      h2 += ((b1 >>> 20) | (b2 << 12)) & 0x3FFFFFF;
      h3 += ((b2 >>> 14) | (b3 << 18)) & 0x3FFFFFF;
      h4 += (b3 >>> 8) | (b4 << 24);

      final d0 = h0 * r0 + h1 * s4 + h2 * s3 + h3 * s2 + h4 * s1;
      final d1 = h0 * r1 + h1 * r0 + h2 * s4 + h3 * s3 + h4 * s2;
      final d2 = h0 * r2 + h1 * r1 + h2 * r0 + h3 * s4 + h4 * s3;
      final d3 = h0 * r3 + h1 * r2 + h2 * r1 + h3 * r0 + h4 * s4;
      final d4 = h0 * r4 + h1 * r3 + h2 * r2 + h3 * r1 + h4 * r0;

      var carry = d0 >>> 26;
      h0 = d0 & 0x3FFFFFF;
      final t1 = d1 + carry;
      carry = t1 >>> 26;
      h1 = t1 & 0x3FFFFFF;
      final t2 = d2 + carry;
      carry = t2 >>> 26;
      h2 = t2 & 0x3FFFFFF;
      final t3 = d3 + carry;
      carry = t3 >>> 26;
      h3 = t3 & 0x3FFFFFF;
      final t4 = d4 + carry;
      carry = t4 >>> 26;
      h4 = t4 & 0x3FFFFFF;
      h0 += carry * 5;
      carry = h0 >>> 26;
      h0 &= 0x3FFFFFF;
      h1 += carry;
    }

    // Full carry propagation.
    var c = h1 >>> 26;
    h1 &= 0x3FFFFFF;
    h2 += c;
    c = h2 >>> 26;
    h2 &= 0x3FFFFFF;
    h3 += c;
    c = h3 >>> 26;
    h3 &= 0x3FFFFFF;
    h4 += c;
    c = h4 >>> 26;
    h4 &= 0x3FFFFFF;
    h0 += c * 5;
    c = h0 >>> 26;
    h0 &= 0x3FFFFFF;
    h1 += c;

    // Constant-time conditional subtraction of (2^130 - 5).
    var g0 = h0 + 5;
    c = g0 >>> 26;
    g0 &= 0x3FFFFFF;
    var g1 = h1 + c;
    c = g1 >>> 26;
    g1 &= 0x3FFFFFF;
    var g2 = h2 + c;
    c = g2 >>> 26;
    g2 &= 0x3FFFFFF;
    var g3 = h3 + c;
    c = g3 >>> 26;
    g3 &= 0x3FFFFFF;
    final g4 = h4 + c - (1 << 26);

    final mask = (g4 >>> 63) - 1;
    final invMask = ~mask;
    h0 = (h0 & invMask) | (g0 & mask);
    h1 = (h1 & invMask) | (g1 & mask);
    h2 = (h2 & invMask) | (g2 & mask);
    h3 = (h3 & invMask) | (g3 & mask);
    h4 = (h4 & invMask) | (g4 & mask);

    // Pack into 128-bit little-endian integer and add s = otk[16..32] mod 2^128.
    var f0 = (h0 | (h1 << 26)) & 0xFFFFFFFF;
    var f1 = ((h1 >>> 6) | (h2 << 20)) & 0xFFFFFFFF;
    var f2 = ((h2 >>> 12) | (h3 << 14)) & 0xFFFFFFFF;
    var f3 = ((h3 >>> 18) | (h4 << 8)) & 0xFFFFFFFF;

    var sum = f0 + _readU32Le(otk32, 16);
    f0 = sum & 0xFFFFFFFF;
    sum = f1 + _readU32Le(otk32, 20) + (sum >>> 32);
    f1 = sum & 0xFFFFFFFF;
    sum = f2 + _readU32Le(otk32, 24) + (sum >>> 32);
    f2 = sum & 0xFFFFFFFF;
    sum = f3 + _readU32Le(otk32, 28) + (sum >>> 32);
    f3 = sum & 0xFFFFFFFF;

    final tag = Uint8List(16);
    _writeU32Le(tag, 0, f0);
    _writeU32Le(tag, 4, f1);
    _writeU32Le(tag, 8, f2);
    _writeU32Le(tag, 12, f3);
    return tag;
  }

  static bool _constantTimeEquals(Uint8List a, Uint8List b) {
    if (a.length != b.length) {
      return false;
    }
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  // ---------------------------------------------------------------------------
  // Argon2id v1.3 internals (RFC 9106)
  // ---------------------------------------------------------------------------

  Uint8List _argon2VariableHash(Uint8List input, int outLen) {
    final prefixed = Uint8List(4 + input.length);
    ByteData.sublistView(prefixed, 0, 4).setUint32(0, outLen, Endian.little);
    prefixed.setRange(4, prefixed.length, input);

    if (outLen <= 64) {
      return blake2b(prefixed, outLen: outLen);
    }

    final r = ((outLen + 31) ~/ 32) - 2;
    final out = Uint8List(outLen);
    var v = blake2b(prefixed, outLen: 64);
    out.setRange(0, 32, v);

    var writePos = 32;
    for (var i = 2; i <= r; i++) {
      v = blake2b(v, outLen: 64);
      out.setRange(writePos, writePos + 32, v);
      writePos += 32;
    }

    final remaining = outLen - 32 * r;
    final last = blake2b(v, outLen: remaining);
    out.setRange(writePos, writePos + remaining, last);
    return out;
  }

  static void _bytesToWords(Uint8List bytes, Int64List target, int wordOffset) {
    final view = ByteData.sublistView(bytes);
    for (var i = 0; i < 128; i++) {
      target[wordOffset + i] = view.getInt64(i * 8, Endian.little);
    }
  }

  static int _fBlaMka(int x, int y) {
    final xLo = x & 0xFFFFFFFF;
    final yLo = y & 0xFFFFFFFF;
    return x + y + ((xLo * yLo) << 1);
  }

  static void _argon2Gb(Int64List z, int a, int b, int c, int d) {
    z[a] = _fBlaMka(z[a], z[b]);
    z[d] = _rotr64(z[d] ^ z[a], 32);
    z[c] = _fBlaMka(z[c], z[d]);
    z[b] = _rotr64(z[b] ^ z[c], 24);
    z[a] = _fBlaMka(z[a], z[b]);
    z[d] = _rotr64(z[d] ^ z[a], 16);
    z[c] = _fBlaMka(z[c], z[d]);
    z[b] = _rotr64(z[b] ^ z[c], 63);
  }

  static void _argon2Permute16(
    Int64List z,
    int i0,
    int i1,
    int i2,
    int i3,
    int i4,
    int i5,
    int i6,
    int i7,
    int i8,
    int i9,
    int i10,
    int i11,
    int i12,
    int i13,
    int i14,
    int i15,
  ) {
    _argon2Gb(z, i0, i4, i8, i12);
    _argon2Gb(z, i1, i5, i9, i13);
    _argon2Gb(z, i2, i6, i10, i14);
    _argon2Gb(z, i3, i7, i11, i15);

    _argon2Gb(z, i0, i5, i10, i15);
    _argon2Gb(z, i1, i6, i11, i12);
    _argon2Gb(z, i2, i7, i8, i13);
    _argon2Gb(z, i3, i4, i9, i14);
  }

  static void _argon2PermuteBlock(Int64List z) {
    // Row-wise permutation (8 rows of 16 64-bit words).
    for (var row = 0; row < 8; row++) {
      final base = row * 16;
      _argon2Permute16(
        z,
        base + 0,
        base + 1,
        base + 2,
        base + 3,
        base + 4,
        base + 5,
        base + 6,
        base + 7,
        base + 8,
        base + 9,
        base + 10,
        base + 11,
        base + 12,
        base + 13,
        base + 14,
        base + 15,
      );
    }

    // Column-wise permutation (8 columns of 8 pairs of 64-bit words).
    for (var col = 0; col < 8; col++) {
      final c = col * 2;
      _argon2Permute16(
        z,
        c,
        c + 1,
        16 + c,
        16 + c + 1,
        32 + c,
        32 + c + 1,
        48 + c,
        48 + c + 1,
        64 + c,
        64 + c + 1,
        80 + c,
        80 + c + 1,
        96 + c,
        96 + c + 1,
        112 + c,
        112 + c + 1,
      );
    }
  }

  static void _argon2Compress({
    required Int64List memory,
    required int xWordOffset,
    required int yWordOffset,
    required int outWordOffset,
    required bool xorOutput,
    required Int64List tmpR,
    required Int64List tmpZ,
  }) {
    for (var i = 0; i < 128; i++) {
      final r = memory[xWordOffset + i] ^ memory[yWordOffset + i];
      tmpR[i] = r;
      tmpZ[i] = r;
    }

    _argon2PermuteBlock(tmpZ);

    if (xorOutput) {
      for (var i = 0; i < 128; i++) {
        memory[outWordOffset + i] ^= tmpZ[i] ^ tmpR[i];
      }
    } else {
      for (var i = 0; i < 128; i++) {
        memory[outWordOffset + i] = tmpZ[i] ^ tmpR[i];
      }
    }
  }

  static void _argon2CompressBlocks({
    required Int64List x,
    required Int64List y,
    required Int64List out,
    required Int64List tmpR,
    required Int64List tmpZ,
  }) {
    for (var i = 0; i < 128; i++) {
      final r = x[i] ^ y[i];
      tmpR[i] = r;
      tmpZ[i] = r;
    }

    _argon2PermuteBlock(tmpZ);

    for (var i = 0; i < 128; i++) {
      out[i] = tmpZ[i] ^ tmpR[i];
    }
  }

  static void _argon2NextAddresses({
    required Int64List inputBlock,
    required Int64List addressBlock,
    required Int64List zeroBlock,
    required Int64List tmpAddr,
    required Int64List tmpR,
    required Int64List tmpZ,
  }) {
    inputBlock[6] += 1;
    _argon2CompressBlocks(
      x: zeroBlock,
      y: inputBlock,
      out: tmpAddr,
      tmpR: tmpR,
      tmpZ: tmpZ,
    );
    _argon2CompressBlocks(
      x: zeroBlock,
      y: tmpAddr,
      out: addressBlock,
      tmpR: tmpR,
      tmpZ: tmpZ,
    );
  }
}
