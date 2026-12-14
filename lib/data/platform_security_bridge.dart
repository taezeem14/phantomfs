import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import '../core/crypto/crypto_engine.dart';

/// Flutter bridge to native Android security primitives:
/// - `FLAG_SECURE` screen capture / app-switcher thumbnail blocking
/// - Hardware-backed Android Keystore AES-256-GCM token wrapping
/// - BiometricPrompt authentication via `local_auth`
/// - Accelerometer shake-to-panic event stream
///
/// All calls degrade gracefully under headless widget tests and non-Android
/// hosts where platform channels are absent.
class PlatformSecurityBridge {
  PlatformSecurityBridge({
    MethodChannel? securityChannel,
    EventChannel? shakeChannel,
    LocalAuthentication? localAuth,
  }) : _securityChannel =
           securityChannel ?? const MethodChannel(_securityChannelName),
       _shakeChannel = shakeChannel ?? const EventChannel(_shakeChannelName),
       _localAuth = localAuth ?? LocalAuthentication();

  static const String _securityChannelName = 'dev.phantomfs/security';
  static const String _shakeChannelName = 'dev.phantomfs/shake';

  final MethodChannel _securityChannel;
  final EventChannel _shakeChannel;
  final LocalAuthentication _localAuth;

  Stream<void>? _shakeStream;

  /// Returns `true` when the native window is protected by `FLAG_SECURE`.
  Future<bool> isFlagSecureEnabled() async {
    try {
      final enabled = await _securityChannel.invokeMethod<bool>(
        'isFlagSecureEnabled',
      );
      return enabled ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Explicitly re-asserts `FLAG_SECURE` on the native Android window.
  Future<bool> enforceFlagSecure() async {
    try {
      final enforced = await _securityChannel.invokeMethod<bool>(
        'setFlagSecure',
      );
      return enforced ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Reports whether the Android Keystore wrapping key resides in hardware
  /// (TEE or StrongBox).
  Future<bool> isKeystoreHardwareBacked() async {
    try {
      final backed = await _securityChannel.invokeMethod<bool>(
        'isKeystoreHardwareBacked',
      );
      return backed ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Returns `true` if device hardware supports biometrics and can check them.
  Future<bool> isBiometricAvailable() async {
    try {
      final canCheck = await _localAuth.canCheckBiometrics;
      final isSupported = await _localAuth.isDeviceSupported();
      return canCheck && isSupported;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on UnsupportedError {
      return false;
    }
  }

  /// Prompts the user for biometric verification via Android BiometricPrompt.
  Future<bool> authenticateBiometric({
    String reason = 'Authenticate to unlock PhantomFS',
  }) async {
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    } on UnsupportedError {
      return false;
    }
  }

  /// Seals [token] using the hardware-backed Android Keystore AES-256-GCM key.
  ///
  /// Returns a Base64-encoded `[12B IV | ciphertext + tag]` blob, or `null`
  /// when Keystore is unavailable.
  Future<String?> sealBiometricToken(String token) async {
    if (token.isEmpty) return null;
    final utf8Bytes = Uint8List.fromList(utf8.encode(token));
    try {
      final plaintextBase64 = base64Encode(utf8Bytes);
      return await _securityChannel.invokeMethod<String>(
        'sealToken',
        <String, Object?>{'plaintextBase64': plaintextBase64},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } finally {
      zeroizeBytes(utf8Bytes);
    }
  }

  /// Unseals a Base64 blob previously created by [sealBiometricToken].
  ///
  /// Returns the original token string, or `null` if the key was wiped,
  /// tampered with, or unavailable.
  Future<String?> unsealBiometricToken(String sealed) async {
    if (sealed.isEmpty) return null;
    try {
      final plaintextBase64 = await _securityChannel.invokeMethod<String>(
        'unsealToken',
        <String, Object?>{'sealedBase64': sealed},
      );
      if (plaintextBase64 == null || plaintextBase64.isEmpty) {
        return null;
      }
      final decoded = Uint8List.fromList(base64Decode(plaintextBase64));
      try {
        return utf8.decode(decoded);
      } finally {
        zeroizeBytes(decoded);
      }
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on FormatException {
      return null;
    }
  }

  /// Permanently deletes the hardware-backed Keystore wrapping key.
  Future<void> wipeBiometricKeystore() async {
    try {
      await _securityChannel.invokeMethod<bool>('wipeKeystore');
    } on MissingPluginException {
      // Safe no-op in tests or non-Android runtimes.
    } on PlatformException {
      // Safe no-op if Keystore is unavailable.
    }
  }

  /// Broadcast stream emitting an event whenever a sharp device shake is
  /// detected by the Android accelerometer.
  Stream<void> get onShakeDetected {
    return _shakeStream ??= _shakeChannel
        .receiveBroadcastStream()
        .handleError(
          (Object _) {},
          test: (Object? error) =>
              error is MissingPluginException || error is PlatformException,
        )
        .map<void>((Object? _) {});
  }
}
