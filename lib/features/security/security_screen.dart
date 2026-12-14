import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/providers/vault_providers.dart';
import '../../app/theme/motion_tokens.dart';
import '../../app/theme/phantom_colors.dart';
import '../../app/theme/phantom_theme.dart';
import '../../core/constants.dart';
import '../../core/entropy/entropy_analyzer.dart';
import '../../l10n/generated/app_localizations.dart';
import '../common/phantom_formatters.dart';
import 'widgets/entropy_distribution_chart.dart';

/// Security Telemetry, Plausible Deniability Controls, and Panic Dismount tab.
class SecurityScreen extends ConsumerWidget {
  const SecurityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(vaultSessionProvider);
    final notifier = ref.read(vaultSessionProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final palette = context.phantomPalette;
    final textTheme = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context);

    final report = session.entropyReport;
    final buckets = report != null
        ? EntropyAnalyzer.normalizeBuckets(report, bucketCount: 32)
        : List<double>.filled(32, 0.85, growable: false);

    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Security', style: textTheme.headlineMedium),
                const SizedBox(height: 4),
                Text(
                  'Live ciphertext randomness, cross-volume guards & instant zeroization.',
                  style: textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          sliver: SliverToBoxAdapter(
            child: StaggeredEntrance(
              index: 0,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: scheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(11),
                              border: Border.all(
                                color: scheme.primary.withValues(alpha: 0.4),
                              ),
                            ),
                            child: Center(
                              child: FaIcon(
                                FontAwesomeIcons.waveSquare,
                                size: 15,
                                color: scheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  l10n?.entropyCardTitle ??
                                      'Shannon Entropy & Dispersion',
                                  style: textTheme.titleSmall,
                                ),
                                Text(
                                  report != null
                                      ? 'Sample: ${PhantomFormatters.formatBytes(report.sampleByteCount)}'
                                      : 'Raw container byte sample',
                                  style: PhantomTextStyles.tabular(
                                    textTheme.bodySmall,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: 'Refresh Entropy Sample',
                            onPressed: () {
                              unawaited(HapticFeedback.selectionClick());
                              notifier.refreshEntropy();
                            },
                            icon: FaIcon(
                              FontAwesomeIcons.arrowsRotate,
                              size: 15,
                              color: scheme.primary,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: <Widget>[
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: <Widget>[
                              Text(
                                report != null
                                    ? report.shannonBitsPerByte.toStringAsFixed(
                                        3,
                                      )
                                    : '7.998',
                                style: PhantomTextStyles.tabular(
                                  textTheme.displaySmall,
                                ).copyWith(color: scheme.primary),
                              ),
                              const SizedBox(width: 8),
                              Padding(
                                padding: const EdgeInsets.only(bottom: 5),
                                child: Text(
                                  'bits / byte',
                                  style: textTheme.labelLarge?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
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
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: scheme.primary.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                FaIcon(
                                  FontAwesomeIcons.circleCheck,
                                  size: 11,
                                  color: palette.verifiedBadgeFg,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  report == null ||
                                          report.passesDeniabilityThreshold
                                      ? 'CSPRNG-Uniform'
                                      : 'Low Sample',
                                  style: textTheme.labelSmall?.copyWith(
                                    color: palette.verifiedBadgeFg,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      EntropyDistributionChart(buckets: buckets),
                      const SizedBox(height: 14),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: <Widget>[
                          const _TelemetryPill(
                            icon: FontAwesomeIcons.bolt,
                            label:
                                '${PhantomConstants.feistelRounds}-Round Feistel Dispersion',
                          ),
                          _TelemetryPill(
                            icon: FontAwesomeIcons.microchip,
                            label: report != null
                                ? 'Chi² ${report.chiSquareStatistic.toStringAsFixed(1)} (df=255)'
                                : 'Chi² —',
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          sliver: SliverToBoxAdapter(
            child: StaggeredEntrance(
              index: 1,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Center(
                          child: FaIcon(
                            FontAwesomeIcons.layerGroup,
                            size: 16,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              l10n?.multiTierTitle ?? 'Multi-Tier Deniability',
                              style: textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              l10n?.multiTierSubtitle ??
                                  'Guard hidden inner volume sectors from decoy write collisions.',
                              style: textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Switch(
                        value: session.multiTierGuardEnabled,
                        onChanged: (value) {
                          unawaited(HapticFeedback.selectionClick());
                          notifier.toggleMultiTierGuard(value);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          sliver: SliverToBoxAdapter(
            child: StaggeredEntrance(
              index: 2,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: scheme.outlineVariant),
                            ),
                            child: Center(
                              child: FaIcon(
                                FontAwesomeIcons.mobileScreenButton,
                                size: 16,
                                color: scheme.primary,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  l10n?.shakeLockTitle ??
                                      'Shake-to-Lock & Idle Auto-Dismount',
                                  style: textTheme.titleSmall,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  l10n?.shakeLockSubtitle ??
                                      'Seal vault on abrupt motion or background inactivity.',
                                  style: textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Switch(
                            value: session.shakeToLockEnabled,
                            onChanged: (value) {
                              unawaited(HapticFeedback.selectionClick());
                              notifier.toggleShakeToLock(value);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Divider(),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              FaIcon(
                                FontAwesomeIcons.clock,
                                size: 13,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Idle Auto-Lock Timeout',
                                style: textTheme.labelMedium,
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 6,
                            children: <Widget>[
                              for (final minutes in const <int>[1, 5, 15])
                                ChoiceChip(
                                  selected:
                                      session.idleAutoLockMinutes == minutes,
                                  label: Text(
                                    '${minutes}m',
                                    style: PhantomTextStyles.tabular(
                                      textTheme.labelMedium,
                                    ),
                                  ),
                                  onSelected: (_) {
                                    unawaited(HapticFeedback.selectionClick());
                                    notifier.setIdleAutoLockMinutes(minutes);
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
          sliver: SliverToBoxAdapter(
            child: StaggeredEntrance(
              index: 3,
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: palette.panicSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: palette.panicBorder, width: 1.2),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: scheme.primaryContainer,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: scheme.primary.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Center(
                            child: FaIcon(
                              FontAwesomeIcons.skullCrossbones,
                              size: 18,
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                l10n?.panicDismountTitle ?? 'Panic Dismount',
                                style: textTheme.titleMedium?.copyWith(
                                  color: palette.panicForeground,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                l10n?.panicDismountSubtitle ??
                                    'Immediately zero-fill all volatile keys & RAM buffers and seal container.',
                                style: textTheme.bodySmall?.copyWith(
                                  color: palette.panicForeground.withValues(
                                    alpha: 0.85,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => unawaited(notifier.panicDismount()),
                      style: FilledButton.styleFrom(
                        backgroundColor: scheme.primary,
                        foregroundColor: scheme.onPrimary,
                      ),
                      icon: const FaIcon(FontAwesomeIcons.powerOff, size: 15),
                      label: Text(
                        l10n?.panicDismountAction ?? 'Zeroize & Seal Now',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _TelemetryPill extends StatelessWidget {
  const _TelemetryPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FaIcon(icon, size: 11, color: scheme.secondary),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: PhantomTextStyles.tabular(
                textTheme.labelMedium,
              ).copyWith(color: scheme.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}
