import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/core.dart';
import '../../data/data.dart';

/// User-selected Material theme mode (defaults to deep monochromatic purple dark).
final StateProvider<ThemeMode> themeModeProvider = StateProvider<ThemeMode>(
  (Ref ref) => ThemeMode.dark,
);

/// Primary container & volume repository (overridable in widget tests).
final Provider<VaultRepository> vaultRepositoryProvider =
    Provider<VaultRepository>((Ref ref) {
      final repo = VaultRepository();
      ref.onDispose(() {
        unawaited(repo.close());
      });
      return repo;
    });

/// Native Android security channel bridge (FLAG_SECURE, Keystore, shake).
final Provider<PlatformSecurityBridge> securityBridgeProvider =
    Provider<PlatformSecurityBridge>((Ref ref) => PlatformSecurityBridge());

/// Main reactive vault session provider.
final StateNotifierProvider<VaultSessionNotifier, VaultSessionState>
vaultSessionProvider =
    StateNotifierProvider<VaultSessionNotifier, VaultSessionState>((Ref ref) {
      final repository = ref.watch(vaultRepositoryProvider);
      final bridge = ref.watch(securityBridgeProvider);
      return VaultSessionNotifier(
        repository: repository,
        securityBridge: bridge,
      );
    });

/// Immutable snapshot of the active PhantomFS vault session.
@immutable
class VaultSessionState {
  const VaultSessionState({
    this.isInitializing = true,
    this.isUnlocked = false,
    this.isDerivingKeys = false,
    this.kdfProgress = 0.0,
    this.kdfStage = 'Awaiting tier passphrase',
    this.kdfElapsedMs = 0,
    this.kdfIteration = 0,
    this.activeVolume,
    this.entries = const <VaultEntry>[],
    this.currentParentId = 'root',
    this.directoryTrail = const <VaultEntry>[],
    this.selectedCategory = VaultFileCategory.all,
    this.searchQuery = '',
    this.allocation,
    this.entropyReport,
    this.multiTierGuardEnabled = true,
    this.shakeToLockEnabled = true,
    this.idleAutoLockMinutes = 5,
    this.biometricAvailable = false,
    this.biometricEnrolled = false,
    this.flagSecureActive = false,
    this.activeViewerBuffer,
    this.errorMessage,
    this.containerInfo,
    this.lastPanicTimestamp,
  });

  final bool isInitializing;
  final bool isUnlocked;
  final bool isDerivingKeys;
  final double kdfProgress;
  final String kdfStage;
  final int kdfElapsedMs;
  final int kdfIteration;
  final PhantomVolume? activeVolume;
  final List<VaultEntry> entries;
  final String currentParentId;
  final List<VaultEntry> directoryTrail;
  final VaultFileCategory selectedCategory;
  final String searchQuery;
  final StorageAllocation? allocation;
  final EntropyReport? entropyReport;
  final bool multiTierGuardEnabled;
  final bool shakeToLockEnabled;
  final int idleAutoLockMinutes;
  final bool biometricAvailable;
  final bool biometricEnrolled;
  final bool flagSecureActive;
  final VolatileFileBuffer? activeViewerBuffer;
  final String? errorMessage;
  final VaultContainerInfo? containerInfo;
  final DateTime? lastPanicTimestamp;

  VaultSessionState copyWith({
    bool? isInitializing,
    bool? isUnlocked,
    bool? isDerivingKeys,
    double? kdfProgress,
    String? kdfStage,
    int? kdfElapsedMs,
    int? kdfIteration,
    PhantomVolume? activeVolume,
    bool clearActiveVolume = false,
    List<VaultEntry>? entries,
    String? currentParentId,
    List<VaultEntry>? directoryTrail,
    VaultFileCategory? selectedCategory,
    String? searchQuery,
    StorageAllocation? allocation,
    EntropyReport? entropyReport,
    bool? multiTierGuardEnabled,
    bool? shakeToLockEnabled,
    int? idleAutoLockMinutes,
    bool? biometricAvailable,
    bool? biometricEnrolled,
    bool? flagSecureActive,
    VolatileFileBuffer? activeViewerBuffer,
    bool clearActiveViewerBuffer = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    VaultContainerInfo? containerInfo,
    DateTime? lastPanicTimestamp,
  }) {
    return VaultSessionState(
      isInitializing: isInitializing ?? this.isInitializing,
      isUnlocked: isUnlocked ?? this.isUnlocked,
      isDerivingKeys: isDerivingKeys ?? this.isDerivingKeys,
      kdfProgress: kdfProgress ?? this.kdfProgress,
      kdfStage: kdfStage ?? this.kdfStage,
      kdfElapsedMs: kdfElapsedMs ?? this.kdfElapsedMs,
      kdfIteration: kdfIteration ?? this.kdfIteration,
      activeVolume: clearActiveVolume
          ? null
          : (activeVolume ?? this.activeVolume),
      entries: entries ?? this.entries,
      currentParentId: currentParentId ?? this.currentParentId,
      directoryTrail: directoryTrail ?? this.directoryTrail,
      selectedCategory: selectedCategory ?? this.selectedCategory,
      searchQuery: searchQuery ?? this.searchQuery,
      allocation: allocation ?? this.allocation,
      entropyReport: entropyReport ?? this.entropyReport,
      multiTierGuardEnabled:
          multiTierGuardEnabled ?? this.multiTierGuardEnabled,
      shakeToLockEnabled: shakeToLockEnabled ?? this.shakeToLockEnabled,
      idleAutoLockMinutes: idleAutoLockMinutes ?? this.idleAutoLockMinutes,
      biometricAvailable: biometricAvailable ?? this.biometricAvailable,
      biometricEnrolled: biometricEnrolled ?? this.biometricEnrolled,
      flagSecureActive: flagSecureActive ?? this.flagSecureActive,
      activeViewerBuffer: clearActiveViewerBuffer
          ? null
          : (activeViewerBuffer ?? this.activeViewerBuffer),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      containerInfo: containerInfo ?? this.containerInfo,
      lastPanicTimestamp: lastPanicTimestamp ?? this.lastPanicTimestamp,
    );
  }
}

/// Manages vault container initialization, Argon2id key derivation telemetry,
/// multi-tier plausible deniability mounting, RAM-only file buffers, and
/// immediate panic zeroization.
class VaultSessionNotifier extends StateNotifier<VaultSessionState> {
  VaultSessionNotifier({
    required VaultRepository repository,
    required PlatformSecurityBridge securityBridge,
  }) : _repository = repository,
       _securityBridge = securityBridge,
       super(const VaultSessionState()) {
    _shakeSubscription = _securityBridge.onShakeDetected.listen((_) {
      if (state.shakeToLockEnabled && state.isUnlocked) {
        unawaited(panicDismount());
      }
    });
  }

  final VaultRepository _repository;
  final PlatformSecurityBridge _securityBridge;

  StreamSubscription<void>? _shakeSubscription;
  Timer? _idleTimer;
  Timer? _kdfTicker;
  String? _sealedBiometricPassphrase;
  bool _bootstrapped = false;

  /// Initializes the local zero-signature container, checks hardware security
  /// capabilities (`FLAG_SECURE`, biometrics), and seeds a default multi-tier
  /// container on first launch.
  Future<void> bootstrap() async {
    if (_bootstrapped) return;
    _bootstrapped = true;

    state = state.copyWith(
      isInitializing: true,
      clearErrorMessage: true,
      kdfStage: 'Preparing zero-signature container',
    );

    try {
      await _repository.initialize();
      if (!_repository.hasSeededDefaultDemo) {
        await _repository.initializeDefaultMultiTierVault();
      }

      final biometricAvailable = await _securityBridge.isBiometricAvailable();
      final flagSecureActive = await _securityBridge.isFlagSecureEnabled();
      final entropy = _repository.computeLiveEntropy();

      state = state.copyWith(
        isInitializing: false,
        biometricAvailable: biometricAvailable,
        flagSecureActive: flagSecureActive,
        containerInfo: _repository.containerInfo,
        entropyReport: entropy,
        kdfStage: 'Awaiting tier passphrase',
      );
    } catch (error) {
      state = state.copyWith(
        isInitializing: false,
        errorMessage: 'Failed to initialize container: $error',
        kdfStage: 'Initialization error',
      );
    }
  }

  /// Authenticates [passphrase] (with optional [customDomainTag]) against the
  /// zero-signature container using Argon2id + 4-round Feistel dispersion.
  Future<bool> unlock(String passphrase, {String? customDomainTag}) async {
    if (passphrase.isEmpty || state.isDerivingKeys) {
      return false;
    }

    if (!_bootstrapped) {
      await bootstrap();
    }

    final stopwatch = Stopwatch()..start();
    state = state.copyWith(
      isDerivingKeys: true,
      kdfProgress: 0.08,
      kdfStage: 'Deriving domain-separated salt',
      kdfElapsedMs: 0,
      kdfIteration: 1,
      clearErrorMessage: true,
    );

    // Yield one frame so the unlock ripple and progress bar animate smoothly.
    await Future<void>.delayed(const Duration(milliseconds: 24));

    _kdfTicker?.cancel();
    _kdfTicker = Timer.periodic(const Duration(milliseconds: 45), (_) {
      if (!mounted || !state.isDerivingKeys) return;
      final elapsed = stopwatch.elapsedMilliseconds;
      final syntheticProgress = (state.kdfProgress + 0.04).clamp(0.08, 0.92);
      final iter =
          ((syntheticProgress * PhantomConstants.defaultArgon2Iterations)
                  .ceil())
              .clamp(1, PhantomConstants.defaultArgon2Iterations);
      state = state.copyWith(
        kdfElapsedMs: elapsed,
        kdfProgress: syntheticProgress,
        kdfIteration: iter,
      );
    });

    try {
      final volume = await _repository.unlockWithPassphrase(
        passphrase,
        customDomainTag: customDomainTag,
        onProgress: (double progress, String stage) {
          if (!mounted) return;
          final iter =
              ((progress * PhantomConstants.defaultArgon2Iterations).ceil())
                  .clamp(1, PhantomConstants.defaultArgon2Iterations);
          state = state.copyWith(
            kdfProgress: progress.clamp(0.0, 1.0),
            kdfStage: stage,
            kdfElapsedMs: stopwatch.elapsedMilliseconds,
            kdfIteration: iter,
          );
        },
      );

      _kdfTicker?.cancel();
      stopwatch.stop();

      if (volume == null) {
        unawaited(HapticFeedback.vibrate());
        state = state.copyWith(
          isDerivingKeys: false,
          isUnlocked: false,
          kdfProgress: 0.0,
          kdfElapsedMs: stopwatch.elapsedMilliseconds,
          kdfIteration: 0,
          kdfStage: 'Authentication rejected',
          errorMessage:
              'Passphrase could not authenticate any volume tier. Zero metadata disclosed.',
        );
        return false;
      }

      // Optionally wrap a hardware-backed biometric unlock token for quick
      // re-authentication on non-duress volumes.
      if (state.biometricAvailable && volume.tier != VolumeTier.duress) {
        final sealed = await _securityBridge.sealBiometricToken(passphrase);
        if (sealed != null && sealed.isNotEmpty) {
          _sealedBiometricPassphrase = sealed;
        }
      }

      final entries = volume.listEntries(
        parentId: 'root',
        category: VaultFileCategory.all,
      );
      final allocation = _repository.computeAllocation(activeVolume: volume);
      final entropy = _repository.computeLiveEntropy();

      state = state.copyWith(
        isDerivingKeys: false,
        isUnlocked: true,
        kdfProgress: 1.0,
        kdfStage: 'Authenticated ${volume.tier.displayName}',
        kdfElapsedMs: stopwatch.elapsedMilliseconds,
        kdfIteration: PhantomConstants.defaultArgon2Iterations,
        activeVolume: volume,
        entries: entries,
        currentParentId: 'root',
        directoryTrail: const <VaultEntry>[],
        selectedCategory: VaultFileCategory.all,
        searchQuery: '',
        allocation: allocation,
        entropyReport: entropy,
        multiTierGuardEnabled: volume.readOnlyGuard,
        biometricEnrolled: _sealedBiometricPassphrase != null,
        containerInfo: _repository.containerInfo,
        clearErrorMessage: true,
      );

      unawaited(HapticFeedback.mediumImpact());
      _resetIdleTimer();
      return true;
    } catch (error) {
      _kdfTicker?.cancel();
      stopwatch.stop();
      state = state.copyWith(
        isDerivingKeys: false,
        isUnlocked: false,
        kdfProgress: 0.0,
        kdfElapsedMs: stopwatch.elapsedMilliseconds,
        kdfStage: 'Key derivation failed',
        errorMessage: 'Unlock error: $error',
      );
      return false;
    }
  }

  /// Authenticates via Android BiometricPrompt and unseals the Keystore-wrapped
  /// volume token.
  Future<bool> unlockWithBiometrics() async {
    if (state.isDerivingKeys) return false;
    final available = await _securityBridge.isBiometricAvailable();
    if (!available) {
      state = state.copyWith(
        biometricAvailable: false,
        errorMessage:
            'Biometric hardware is unavailable on this device. Enter your tier passphrase.',
      );
      return false;
    }

    final sealed = _sealedBiometricPassphrase;
    if (sealed == null) {
      state = state.copyWith(
        errorMessage:
            'Unlock once with a tier passphrase to enroll hardware-backed biometric unsealing.',
      );
      return false;
    }

    final verified = await _securityBridge.authenticateBiometric(
      reason: 'Verify biometrics to unseal PhantomFS volume',
    );
    if (!verified) {
      return false;
    }

    final recovered = await _securityBridge.unsealBiometricToken(sealed);
    if (recovered == null || recovered.isEmpty) {
      _sealedBiometricPassphrase = null;
      state = state.copyWith(
        biometricEnrolled: false,
        errorMessage:
            'Hardware Keystore token invalidated. Unlock with your tier passphrase.',
      );
      return false;
    }

    return unlock(recovered);
  }

  void selectCategory(VaultFileCategory category) {
    final volume = state.activeVolume;
    if (volume == null || !volume.isMounted) return;
    _resetIdleTimer();
    final entries = volume.listEntries(
      parentId: state.currentParentId,
      category: category,
      searchQuery: state.searchQuery,
    );
    state = state.copyWith(
      selectedCategory: category,
      entries: entries,
      clearErrorMessage: true,
    );
  }

  void setSearchQuery(String query) {
    final volume = state.activeVolume;
    if (volume == null || !volume.isMounted) return;
    _resetIdleTimer();
    final entries = volume.listEntries(
      parentId: state.currentParentId,
      category: state.selectedCategory,
      searchQuery: query,
    );
    state = state.copyWith(searchQuery: query, entries: entries);
  }

  void openDirectory(String parentId) {
    final volume = state.activeVolume;
    if (volume == null || !volume.isMounted) return;
    _resetIdleTimer();

    List<VaultEntry> nextTrail;
    if (parentId == 'root') {
      nextTrail = const <VaultEntry>[];
    } else {
      final existingIdx = state.directoryTrail.indexWhere(
        (VaultEntry e) => e.id == parentId,
      );
      if (existingIdx >= 0) {
        nextTrail = state.directoryTrail.sublist(0, existingIdx + 1);
      } else {
        final dirEntry = volume.getEntry(parentId);
        nextTrail = dirEntry != null
            ? <VaultEntry>[...state.directoryTrail, dirEntry]
            : state.directoryTrail;
      }
    }

    final entries = volume.listEntries(
      parentId: parentId,
      category: state.selectedCategory,
      searchQuery: state.searchQuery,
    );
    state = state.copyWith(
      currentParentId: parentId,
      directoryTrail: nextTrail,
      entries: entries,
      clearErrorMessage: true,
    );
  }

  void navigateUp() {
    if (state.directoryTrail.isEmpty) {
      openDirectory('root');
      return;
    }
    if (state.directoryTrail.length == 1) {
      openDirectory('root');
      return;
    }
    final parent = state.directoryTrail[state.directoryTrail.length - 2];
    openDirectory(parent.id);
  }

  Future<bool> importFile({
    required String name,
    required Uint8List bytes,
    String? mimeType,
  }) async {
    final volume = state.activeVolume;
    if (volume == null || !volume.isMounted) return false;
    _resetIdleTimer();

    try {
      volume.writeFile(
        name: name,
        plaintextBytes: bytes,
        parentId: state.currentParentId,
        mimeType: mimeType,
      );
      _refreshVolumeView(volume);
      unawaited(HapticFeedback.lightImpact());
      return true;
    } on PhantomVolumeException catch (error) {
      state = state.copyWith(errorMessage: error.message);
      return false;
    } finally {
      zeroizeBytes(bytes);
    }
  }

  Future<bool> createNote({
    required String name,
    required String content,
  }) async {
    final plaintext = Uint8List.fromList(utf8.encode(content));
    return importFile(
      name: name,
      bytes: plaintext,
      mimeType: name.toLowerCase().endsWith('.md')
          ? 'text/markdown'
          : 'text/plain',
    );
  }

  Future<bool> createFolder(String name) async {
    final volume = state.activeVolume;
    if (volume == null || !volume.isMounted) return false;
    _resetIdleTimer();

    try {
      volume.createDirectory(name: name, parentId: state.currentParentId);
      _refreshVolumeView(volume);
      unawaited(HapticFeedback.lightImpact());
      return true;
    } on PhantomVolumeException catch (error) {
      state = state.copyWith(errorMessage: error.message);
      return false;
    }
  }

  VolatileFileBuffer? openFileInMemory(String entryId) {
    final volume = state.activeVolume;
    if (volume == null || !volume.isMounted) return null;
    _resetIdleTimer();

    state.activeViewerBuffer?.dispose();
    try {
      final buffer = volume.readFileToMemory(entryId);
      state = state.copyWith(
        activeViewerBuffer: buffer,
        clearErrorMessage: true,
      );
      return buffer;
    } on PhantomVolumeException catch (error) {
      state = state.copyWith(
        clearActiveViewerBuffer: true,
        errorMessage: error.message,
      );
      return null;
    } on PhantomAuthException catch (error) {
      state = state.copyWith(
        clearActiveViewerBuffer: true,
        errorMessage: error.message,
      );
      return null;
    }
  }

  void closeInMemoryBuffer() {
    state.activeViewerBuffer?.dispose();
    if (state.activeViewerBuffer != null) {
      state = state.copyWith(clearActiveViewerBuffer: true);
    }
  }

  Future<bool> deleteEntry(String entryId) async {
    final volume = state.activeVolume;
    if (volume == null || !volume.isMounted) return false;
    _resetIdleTimer();

    if (state.activeViewerBuffer?.entry.id == entryId) {
      closeInMemoryBuffer();
    }

    try {
      volume.deleteEntry(entryId);
      _refreshVolumeView(volume);
      unawaited(HapticFeedback.lightImpact());
      return true;
    } on PhantomVolumeException catch (error) {
      state = state.copyWith(errorMessage: error.message);
      return false;
    }
  }

  void toggleMultiTierGuard(bool enabled) {
    final volume = state.activeVolume;
    if (volume == null || !volume.isMounted) {
      state = state.copyWith(multiTierGuardEnabled: enabled);
      return;
    }
    _resetIdleTimer();
    try {
      volume.setReadOnlyGuard(enabled);
      state = state.copyWith(
        multiTierGuardEnabled: volume.readOnlyGuard,
        clearErrorMessage: true,
      );
    } on PhantomVolumeException catch (error) {
      state = state.copyWith(errorMessage: error.message);
    }
  }

  void toggleShakeToLock(bool enabled) {
    state = state.copyWith(shakeToLockEnabled: enabled);
  }

  void setIdleAutoLockMinutes(int minutes) {
    state = state.copyWith(idleAutoLockMinutes: minutes);
    if (state.isUnlocked) {
      _resetIdleTimer();
    }
  }

  void refreshEntropy() {
    if (!_bootstrapped) return;
    final entropy = _repository.computeLiveEntropy();
    state = state.copyWith(entropyReport: entropy);
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearErrorMessage: true);
    }
  }

  void recordUserActivity() {
    if (state.isUnlocked) {
      _resetIdleTimer();
    }
  }

  /// Handles OS backgrounding (`paused`/`inactive`/`hidden`) by immediately
  /// wiping any open RAM viewer buffer and sealing the vault when auto-lock
  /// protection is active.
  void onAppLifecycleChanged(AppLifecycleState lifecycleState) {
    if (lifecycleState == AppLifecycleState.paused ||
        lifecycleState == AppLifecycleState.hidden ||
        lifecycleState == AppLifecycleState.detached) {
      closeInMemoryBuffer();
      if (state.isUnlocked && state.shakeToLockEnabled) {
        dismount();
      }
    }
  }

  /// Tactile Panic Dismount: immediately zero-fills active volatile buffers,
  /// dismounts and zeroizes volume keys, clears biometric Keystore wrapping,
  /// and snaps back to the locked state.
  Future<void> panicDismount() async {
    unawaited(HapticFeedback.heavyImpact());
    _idleTimer?.cancel();
    _kdfTicker?.cancel();

    state.activeViewerBuffer?.dispose();
    state.activeVolume?.dismount();
    _sealedBiometricPassphrase = null;
    await _securityBridge.wipeBiometricKeystore();

    state = state.copyWith(
      isUnlocked: false,
      isDerivingKeys: false,
      kdfProgress: 0.0,
      kdfElapsedMs: 0,
      kdfIteration: 0,
      kdfStage: 'Panic zeroization completed',
      clearActiveVolume: true,
      clearActiveViewerBuffer: true,
      entries: const <VaultEntry>[],
      currentParentId: 'root',
      directoryTrail: const <VaultEntry>[],
      searchQuery: '',
      biometricEnrolled: false,
      lastPanicTimestamp: DateTime.now().toUtc(),
      clearErrorMessage: true,
    );
  }

  /// Standard clean dismount zero-filling active RAM keys and viewer buffers.
  void dismount() {
    _idleTimer?.cancel();
    _kdfTicker?.cancel();

    state.activeViewerBuffer?.dispose();
    state.activeVolume?.dismount();

    state = state.copyWith(
      isUnlocked: false,
      isDerivingKeys: false,
      kdfProgress: 0.0,
      kdfElapsedMs: 0,
      kdfIteration: 0,
      kdfStage: 'Vault sealed — volatile RAM zeroed',
      clearActiveVolume: true,
      clearActiveViewerBuffer: true,
      entries: const <VaultEntry>[],
      currentParentId: 'root',
      directoryTrail: const <VaultEntry>[],
      searchQuery: '',
      clearErrorMessage: true,
    );
  }

  void _refreshVolumeView(PhantomVolume volume) {
    final entries = volume.listEntries(
      parentId: state.currentParentId,
      category: state.selectedCategory,
      searchQuery: state.searchQuery,
    );
    final allocation = _repository.computeAllocation(activeVolume: volume);
    final entropy = _repository.computeLiveEntropy();

    state = state.copyWith(
      entries: entries,
      allocation: allocation,
      entropyReport: entropy,
      clearErrorMessage: true,
    );
  }

  void _resetIdleTimer() {
    _idleTimer?.cancel();
    final minutes = state.idleAutoLockMinutes;
    if (!state.isUnlocked || minutes <= 0) return;
    _idleTimer = Timer(Duration(minutes: minutes), () {
      if (mounted && state.isUnlocked) {
        dismount();
      }
    });
  }

  @override
  void dispose() {
    unawaited(_shakeSubscription?.cancel());
    _idleTimer?.cancel();
    _kdfTicker?.cancel();
    state.activeViewerBuffer?.dispose();
    state.activeVolume?.dismount();
    super.dispose();
  }
}
