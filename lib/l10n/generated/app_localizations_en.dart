// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'PhantomFS';

  @override
  String get vaultSealedTitle => 'Vault Sealed';

  @override
  String get vaultSealedSubtitle =>
      'Zero-signature container active. Enter tier passphrase or verify biometrics.';

  @override
  String get unlockVaultButton => 'Unlock Volume';

  @override
  String get biometricUnlockButton => 'Biometric Keystore';

  @override
  String get passphraseHint => 'Volume passphrase';

  @override
  String get tierSelectorLabel => 'Domain Tag';

  @override
  String get kdfProgressTitle => 'Argon2id Key Derivation';

  @override
  String get navFiles => 'Files';

  @override
  String get navSecurity => 'Security';

  @override
  String get navSettings => 'Settings';

  @override
  String get panicDismountTitle => 'Panic Dismount';

  @override
  String get panicDismountSubtitle =>
      'Immediately zero-fill all volatile keys & RAM buffers and seal container.';

  @override
  String get panicDismountAction => 'Zeroize & Seal Now';

  @override
  String get entropyCardTitle => 'Shannon Entropy & Dispersion';

  @override
  String get multiTierTitle => 'Multi-Tier Deniability';

  @override
  String get multiTierSubtitle =>
      'Guard hidden inner volume sectors from decoy write collisions.';

  @override
  String get shakeLockTitle => 'Shake-to-Lock & Idle Auto-Dismount';

  @override
  String get shakeLockSubtitle =>
      'Seal vault on abrupt motion or background inactivity.';

  @override
  String get viewerZeroLeakBanner =>
      'In-Memory Volatile Buffer • Zero Disk Footprint';
}
