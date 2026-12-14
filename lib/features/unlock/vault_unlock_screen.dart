import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/providers/vault_providers.dart';
import '../../app/theme/motion_tokens.dart';
import '../../app/theme/phantom_colors.dart';
import '../../app/theme/phantom_theme.dart';
import '../../core/models/vault_models.dart';
import '../../l10n/generated/app_localizations.dart';
import 'widgets/argon2id_derivation_card.dart';
import 'widgets/biometric_ripple_emblem.dart';

/// Vault Unlock & Key Derivation Screen.
///
/// Presents a zero-signature sealed vault with concentric biometric ripples,
/// passphrase + optional domain-tag entry, subtle multi-tier quick-test pills,
/// and live Argon2id derivation telemetry.
class VaultUnlockScreen extends ConsumerStatefulWidget {
  const VaultUnlockScreen({super.key});

  @override
  ConsumerState<VaultUnlockScreen> createState() => _VaultUnlockScreenState();
}

class _VaultUnlockScreenState extends ConsumerState<VaultUnlockScreen> {
  final TextEditingController _passphraseController = TextEditingController();
  final TextEditingController _domainTagController = TextEditingController();
  bool _obscurePassphrase = true;
  bool _showDomainTag = false;
  VolumeTier? _selectedDemoTier;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(vaultSessionProvider.notifier).bootstrap());
    });
  }

  @override
  void dispose() {
    _passphraseController.dispose();
    _domainTagController.dispose();
    super.dispose();
  }

  Future<void> _handleUnlock() async {
    final passphrase = _passphraseController.text;
    if (passphrase.isEmpty) return;
    FocusScope.of(context).unfocus();

    final customTag =
        _showDomainTag && _domainTagController.text.trim().isNotEmpty
        ? _domainTagController.text.trim()
        : null;

    final success = await ref
        .read(vaultSessionProvider.notifier)
        .unlock(passphrase, customDomainTag: customTag);
    if (success && mounted) {
      _passphraseController.clear();
      _domainTagController.clear();
    }
  }

  Future<void> _handleBiometricUnlock() async {
    FocusScope.of(context).unfocus();
    await ref.read(vaultSessionProvider.notifier).unlockWithBiometrics();
  }

  void _applyDemoTier(VolumeTier tier) {
    final demoPassphrase = switch (tier) {
      VolumeTier.decoy => 'phantom-decoy',
      VolumeTier.hidden => 'phantom-hidden',
      VolumeTier.duress => 'phantom-duress',
    };
    setState(() {
      _selectedDemoTier = tier;
      _passphraseController.text = demoPassphrase;
      if (_showDomainTag) {
        _domainTagController.text = tier.defaultDomainTag;
      }
    });
    ref.read(vaultSessionProvider.notifier).clearError();
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(vaultSessionProvider);
    final scheme = Theme.of(context).colorScheme;
    final palette = context.phantomPalette;
    final textTheme = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  StaggeredEntrance(
                    index: 0,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: scheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(11),
                                border: Border.all(
                                  color: scheme.primary.withValues(alpha: 0.4),
                                ),
                              ),
                              child: Center(
                                child: FaIcon(
                                  FontAwesomeIcons.shieldHalved,
                                  size: 16,
                                  color: scheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              l10n?.appTitle ?? 'PhantomFS',
                              style: textTheme.titleLarge,
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: palette.verifiedBadgeBg,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              FaIcon(
                                FontAwesomeIcons.lock,
                                size: 11,
                                color: palette.verifiedBadgeFg,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'OFFLINE',
                                style:
                                    PhantomTextStyles.tabular(
                                      textTheme.labelSmall,
                                    ).copyWith(
                                      color: palette.verifiedBadgeFg,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  StaggeredEntrance(
                    index: 1,
                    child: Center(
                      child: BiometricRippleEmblem(
                        isDeriving: session.isDerivingKeys,
                        isUnlocked: session.isUnlocked,
                        onTap: session.isDerivingKeys
                            ? null
                            : _handleBiometricUnlock,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  StaggeredEntrance(
                    index: 2,
                    child: Column(
                      children: <Widget>[
                        Text(
                          l10n?.vaultSealedTitle ?? 'Vault Sealed',
                          textAlign: TextAlign.center,
                          style: textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          l10n?.vaultSealedSubtitle ??
                              'Zero-signature container active. Enter tier passphrase or verify biometrics.',
                          textAlign: TextAlign.center,
                          style: textTheme.bodyMedium?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (session.lastPanicTimestamp != null) ...<Widget>[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: palette.panicSurface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: palette.panicBorder),
                      ),
                      child: Row(
                        children: <Widget>[
                          FaIcon(
                            FontAwesomeIcons.powerOff,
                            size: 14,
                            color: palette.panicForeground,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Panic dismount sealed container & zero-filled volatile RAM.',
                              style: textTheme.bodySmall?.copyWith(
                                color: palette.panicForeground,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  StaggeredEntrance(
                    index: 3,
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            TextField(
                              controller: _passphraseController,
                              enabled:
                                  !session.isDerivingKeys &&
                                  !session.isInitializing,
                              obscureText: _obscurePassphrase,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => unawaited(_handleUnlock()),
                              decoration: InputDecoration(
                                labelText:
                                    l10n?.passphraseHint ?? 'Volume passphrase',
                                prefixIcon: const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: FaIcon(FontAwesomeIcons.key, size: 16),
                                ),
                                suffixIcon: IconButton(
                                  tooltip: _obscurePassphrase
                                      ? 'Show passphrase'
                                      : 'Hide passphrase',
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassphrase = !_obscurePassphrase;
                                    });
                                  },
                                  icon: FaIcon(
                                    _obscurePassphrase
                                        ? FontAwesomeIcons.eye
                                        : FontAwesomeIcons.eyeSlash,
                                    size: 16,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    'Multi-Tier Quick Fill',
                                    style: textTheme.labelMedium,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TextButton.icon(
                                  style: TextButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                  ),
                                  onPressed: session.isDerivingKeys
                                      ? null
                                      : () {
                                          setState(() {
                                            _showDomainTag = !_showDomainTag;
                                          });
                                        },
                                  icon: FaIcon(
                                    FontAwesomeIcons.sliders,
                                    size: 12,
                                    color: scheme.primary,
                                  ),
                                  label: Text(
                                    _showDomainTag
                                        ? 'Hide Domain Tag'
                                        : (l10n?.tierSelectorLabel ??
                                              'Domain Tag'),
                                    style: textTheme.labelMedium?.copyWith(
                                      color: scheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: <Widget>[
                                _TierDemoChip(
                                  icon: FontAwesomeIcons.shieldHalved,
                                  label: 'Decoy',
                                  selected:
                                      _selectedDemoTier == VolumeTier.decoy,
                                  onTap: session.isDerivingKeys
                                      ? null
                                      : () => _applyDemoTier(VolumeTier.decoy),
                                ),
                                _TierDemoChip(
                                  icon: FontAwesomeIcons.userSecret,
                                  label: 'Hidden',
                                  selected:
                                      _selectedDemoTier == VolumeTier.hidden,
                                  onTap: session.isDerivingKeys
                                      ? null
                                      : () => _applyDemoTier(VolumeTier.hidden),
                                ),
                                _TierDemoChip(
                                  icon: FontAwesomeIcons.ban,
                                  label: 'Duress',
                                  selected:
                                      _selectedDemoTier == VolumeTier.duress,
                                  onTap: session.isDerivingKeys
                                      ? null
                                      : () => _applyDemoTier(VolumeTier.duress),
                                ),
                              ],
                            ),
                            AnimatedSize(
                              duration: PhantomMotion.medium,
                              curve: PhantomMotion.emphasizedDecelerate,
                              child: _showDomainTag
                                  ? Padding(
                                      padding: const EdgeInsets.only(top: 12),
                                      child: TextField(
                                        controller: _domainTagController,
                                        enabled: !session.isDerivingKeys,
                                        decoration: const InputDecoration(
                                          labelText:
                                              'Custom Domain Separation Tag',
                                          hintText: 'phantomfs-v1-tier1',
                                          prefixIcon: Padding(
                                            padding: EdgeInsets.all(14),
                                            child: FaIcon(
                                              FontAwesomeIcons.layerGroup,
                                              size: 15,
                                            ),
                                          ),
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                            if (session.errorMessage != null) ...<Widget>[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: scheme.errorContainer,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: scheme.error.withValues(alpha: 0.45),
                                  ),
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Padding(
                                      padding: const EdgeInsets.only(top: 2),
                                      child: FaIcon(
                                        FontAwesomeIcons.lock,
                                        size: 13,
                                        color: scheme.onErrorContainer,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(
                                        session.errorMessage!,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: scheme.onErrorContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            FilledButton.icon(
                              onPressed:
                                  session.isDerivingKeys ||
                                      session.isInitializing
                                  ? null
                                  : _handleUnlock,
                              icon: session.isDerivingKeys
                                  ? SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: scheme.onPrimary,
                                      ),
                                    )
                                  : const FaIcon(
                                      FontAwesomeIcons.lockOpen,
                                      size: 15,
                                    ),
                              label: Text(
                                session.isDerivingKeys
                                    ? 'Deriving Volume Keys...'
                                    : (l10n?.unlockVaultButton ??
                                          'Unlock Volume'),
                              ),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed:
                                  session.isDerivingKeys ||
                                      session.isInitializing
                                  ? null
                                  : _handleBiometricUnlock,
                              icon: const FaIcon(
                                FontAwesomeIcons.fingerprint,
                                size: 15,
                              ),
                              label: Text(
                                session.biometricEnrolled
                                    ? (l10n?.biometricUnlockButton ??
                                          'Biometric Keystore')
                                    : '${l10n?.biometricUnlockButton ?? 'Biometric Keystore'} (TEE)',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  StaggeredEntrance(
                    index: 4,
                    child: Argon2idDerivationCard(
                      isDeriving: session.isDerivingKeys,
                      progress: session.kdfProgress,
                      stage: session.kdfStage,
                      elapsedMs: session.kdfElapsedMs,
                      iteration: session.kdfIteration,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TierDemoChip extends StatelessWidget {
  const _TierDemoChip({
    required this.icon,
    required this.label,
    required this.selected,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: selected ? scheme.secondaryContainer : scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              FaIcon(
                icon,
                size: 12,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: textTheme.labelMedium?.copyWith(
                  color: selected
                      ? scheme.onSecondaryContainer
                      : scheme.onSurface,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
