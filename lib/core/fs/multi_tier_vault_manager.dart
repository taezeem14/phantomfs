import '../crypto/crypto_engine.dart';
import '../models/vault_models.dart';
import '../storage/block_device.dart';
import 'phantom_volume.dart';

/// Physical root superblock locations created during multi-tier container
/// initialization.
class MultiTierFormatResult {
  const MultiTierFormatResult({
    required this.decoyRootSector,
    this.hiddenRootSector,
    this.duressRootSector,
  });

  final int decoyRootSector;
  final int? hiddenRootSector;
  final int? duressRootSector;
}

/// Orchestrates multi-tier plausible deniability containers where Tier 0
/// (Decoy), Tier 1 (Hidden), and optional Duress volumes coexist inside a
/// single raw noise container with zero plaintext headers.
class MultiTierVaultManager {
  const MultiTierVaultManager._();

  /// Initializes Tier 0 (Decoy), optional Tier 1 (Hidden), and optional Duress
  /// volumes inside [device], ensuring physical sector disjointness across
  /// tiers and cleanly dismounting (zeroizing keys) before returning.
  static MultiTierFormatResult initializeMultiTierContainer({
    required BlockDevice device,
    required PhantomCryptoEngine crypto,
    required String decoyPassphrase,
    String? hiddenPassphrase,
    String? duressPassphrase,
    KdfParams kdfParams = const KdfParams(),
    bool enableDecoyReadOnlyGuard = true,
    void Function(PhantomVolume decoy)? seedDecoy,
    void Function(PhantomVolume hidden)? seedHidden,
    void Function(PhantomVolume duress)? seedDuress,
  }) {
    late final int decoyRootSector;
    final protectedPhysicalSectors = <int>{};

    final decoy = PhantomVolume.formatVolume(
      device: device,
      crypto: crypto,
      passphrase: decoyPassphrase,
      tier: VolumeTier.decoy,
      kdfParams: kdfParams,
      readOnlyGuard: false,
    );
    try {
      seedDecoy?.call(decoy);
      if (enableDecoyReadOnlyGuard) {
        decoy.setReadOnlyGuard(true);
      }
      decoyRootSector = decoy.rootPhysicalSector;
      protectedPhysicalSectors.addAll(decoy.occupiedPhysicalSectors);
    } finally {
      decoy.dismount();
    }

    int? hiddenRootSector;
    if (hiddenPassphrase != null && hiddenPassphrase.isNotEmpty) {
      final hidden = PhantomVolume.formatVolume(
        device: device,
        crypto: crypto,
        passphrase: hiddenPassphrase,
        tier: VolumeTier.hidden,
        kdfParams: kdfParams,
        readOnlyGuard: false,
        avoidPhysicalSectors: protectedPhysicalSectors,
      );
      try {
        seedHidden?.call(hidden);
        hiddenRootSector = hidden.rootPhysicalSector;
        protectedPhysicalSectors.addAll(hidden.occupiedPhysicalSectors);
      } finally {
        hidden.dismount();
      }
    }

    int? duressRootSector;
    if (duressPassphrase != null && duressPassphrase.isNotEmpty) {
      final duress = PhantomVolume.formatVolume(
        device: device,
        crypto: crypto,
        passphrase: duressPassphrase,
        tier: VolumeTier.duress,
        kdfParams: kdfParams,
        readOnlyGuard: false,
        avoidPhysicalSectors: protectedPhysicalSectors,
      );
      try {
        seedDuress?.call(duress);
        duressRootSector = duress.rootPhysicalSector;
      } finally {
        duress.dismount();
      }
    }

    device.flush();
    return MultiTierFormatResult(
      decoyRootSector: decoyRootSector,
      hiddenRootSector: hiddenRootSector,
      duressRootSector: duressRootSector,
    );
  }

  /// Silently attempts to authenticate [passphrase] against each tier in
  /// [candidateTiers] (or [customDomainTag] when supplied), returning the first
  /// mounted [PhantomVolume] or `null` if authentication fails for all tiers.
  static PhantomVolume? tryMount({
    required BlockDevice device,
    required PhantomCryptoEngine crypto,
    required String passphrase,
    List<VolumeTier> candidateTiers = const <VolumeTier>[
      VolumeTier.decoy,
      VolumeTier.hidden,
      VolumeTier.duress,
    ],
    String? customDomainTag,
    KdfParams kdfParams = const KdfParams(),
    void Function(double progress, String stage)? onProgress,
  }) {
    if (customDomainTag != null && customDomainTag.isNotEmpty) {
      final fallbackTier = candidateTiers.isNotEmpty
          ? candidateTiers.first
          : VolumeTier.decoy;
      try {
        return PhantomVolume.mountVolume(
          device: device,
          crypto: crypto,
          passphrase: passphrase,
          tier: fallbackTier,
          customDomainTag: customDomainTag,
          kdfParams: kdfParams,
          onProgress: onProgress,
        );
      } on PhantomAuthException {
        return null;
      }
    }

    if (candidateTiers.isEmpty) {
      return null;
    }

    final totalCandidates = candidateTiers.length;
    for (var i = 0; i < totalCandidates; i++) {
      final tier = candidateTiers[i];
      try {
        final mounted = PhantomVolume.mountVolume(
          device: device,
          crypto: crypto,
          passphrase: passphrase,
          tier: tier,
          kdfParams: kdfParams,
          onProgress: onProgress == null
              ? null
              : (p, stage) {
                  final scaled = (i + p) / totalCandidates;
                  onProgress(scaled.clamp(0.0, 1.0), stage);
                },
        );
        onProgress?.call(1.0, 'Volume authenticated');
        return mounted;
      } on PhantomAuthException {
        // Wrong tier or wrong passphrase — proceed silently to preserve
        // plausible deniability.
      }
    }
    return null;
  }
}
