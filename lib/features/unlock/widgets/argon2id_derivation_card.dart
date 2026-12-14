import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/motion_tokens.dart';
import '../../../app/theme/phantom_theme.dart';
import '../../../core/constants.dart';
import '../../../l10n/generated/app_localizations.dart';

/// Live Argon2id Key Derivation telemetry card displayed on the Vault Unlock
/// screen with animated progress and tabular millisecond/iteration readouts.
class Argon2idDerivationCard extends StatelessWidget {
  const Argon2idDerivationCard({
    super.key,
    required this.isDeriving,
    required this.progress,
    required this.stage,
    required this.elapsedMs,
    required this.iteration,
  });

  final bool isDeriving;
  final double progress;
  final String stage;
  final int elapsedMs;
  final int iteration;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context);

    const memoryMiB = PhantomConstants.defaultArgon2MemoryKiB ~/ 1024;
    final clampedProgress = progress.clamp(0.0, 1.0);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Center(
                    child: FaIcon(
                      FontAwesomeIcons.microchip,
                      size: 14,
                      color: isDeriving
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        l10n?.kdfProgressTitle ?? 'Argon2id Key Derivation',
                        style: textTheme.titleSmall,
                      ),
                      Text(
                        stage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isDeriving
                        ? scheme.secondaryContainer
                        : scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isDeriving
                          ? scheme.primary.withValues(alpha: 0.6)
                          : scheme.outlineVariant,
                    ),
                  ),
                  child: Text(
                    '$elapsedMs ms',
                    style: PhantomTextStyles.tabular(textTheme.labelMedium)
                        .copyWith(
                          color: isDeriving
                              ? scheme.onSecondaryContainer
                              : scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TweenAnimationBuilder<double>(
              tween: Tween<double>(begin: 0.0, end: clampedProgress),
              duration: PhantomMotion.short,
              curve: PhantomMotion.emphasizedDecelerate,
              builder: (context, value, _) {
                return ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: isDeriving || value > 0 ? value : 0,
                    minHeight: 7,
                    backgroundColor: scheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
                  ),
                );
              },
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                const _ParamChip(
                  icon: FontAwesomeIcons.memory,
                  label: 'm=$memoryMiB MiB',
                ),
                const _ParamChip(
                  icon: FontAwesomeIcons.layerGroup,
                  label: 'p=${PhantomConstants.defaultArgon2Parallelism}',
                ),
                _ParamChip(
                  icon: FontAwesomeIcons.arrowsRotate,
                  label:
                      't=$iteration/${PhantomConstants.defaultArgon2Iterations}',
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ParamChip extends StatelessWidget {
  const _ParamChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FaIcon(icon, size: 11, color: scheme.secondary),
          const SizedBox(width: 6),
          Text(
            label,
            style: PhantomTextStyles.tabular(
              textTheme.labelMedium,
            ).copyWith(color: scheme.onSurface),
          ),
        ],
      ),
    );
  }
}
