import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/motion_tokens.dart';
import '../../../app/theme/phantom_colors.dart';
import '../../../app/theme/phantom_theme.dart';
import '../../../core/models/vault_models.dart';
import '../../common/phantom_formatters.dart';

/// Animated monochromatic purple segmented bar displaying Decoy Volume,
/// Hidden Inner Volume, and Unallocated Container Space.
class SegmentedStorageBar extends StatelessWidget {
  const SegmentedStorageBar({
    super.key,
    required this.allocation,
    required this.activeTier,
  });

  final StorageAllocation allocation;
  final VolumeTier activeTier;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = context.phantomPalette;
    final textTheme = Theme.of(context).textTheme;

    // Ensure non-zero active slices remain visually discernible without
    // distorting actual byte labels.
    final decoyFrac = allocation.decoyFraction.clamp(0.0, 1.0);
    final hiddenFrac = allocation.hiddenFraction.clamp(0.0, 1.0);
    final unallocFrac = (1.0 - decoyFrac - hiddenFrac).clamp(0.0, 1.0);

    final visibleDecoy = allocation.decoyUsedSectors > 0
        ? decoyFrac.clamp(0.04, 1.0)
        : 0.0;
    final visibleHidden = allocation.hiddenUsedSectors > 0
        ? hiddenFrac.clamp(0.04, 1.0)
        : 0.0;
    final visibleUnalloc = (1.0 - visibleDecoy - visibleHidden).clamp(0.0, 1.0);
    final norm = visibleDecoy + visibleHidden + visibleUnalloc;
    final dNorm = norm == 0 ? 0.0 : visibleDecoy / norm;
    final hNorm = norm == 0 ? 0.0 : visibleHidden / norm;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Center(
                    child: FaIcon(
                      FontAwesomeIcons.hardDrive,
                      size: 14,
                      color: scheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Container Allocation', style: textTheme.titleSmall),
                      Text(
                        '${allocation.totalSectors} sectors × ${allocation.sectorSizeBytes} B',
                        style: PhantomTextStyles.tabular(textTheme.bodySmall),
                      ),
                    ],
                  ),
                ),
                Text(
                  PhantomFormatters.formatBytes(allocation.totalBytes),
                  style: PhantomTextStyles.tabular(
                    textTheme.titleMedium,
                  ).copyWith(color: scheme.primary),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 14,
                decoration: BoxDecoration(
                  color: palette.unallocatedTier,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final totalW = constraints.maxWidth;
                    return Row(
                      children: <Widget>[
                        AnimatedContainer(
                          duration: PhantomMotion.long,
                          curve: PhantomMotion.emphasizedDecelerate,
                          width: totalW * dNorm,
                          height: 14,
                          color: palette.decoyTier,
                        ),
                        if (dNorm > 0 && hNorm > 0)
                          Container(
                            width: 2,
                            height: 14,
                            color: scheme.surface,
                          ),
                        AnimatedContainer(
                          duration: PhantomMotion.long,
                          curve: PhantomMotion.emphasizedDecelerate,
                          width:
                              (totalW * hNorm -
                                      (dNorm > 0 && hNorm > 0 ? 2 : 0))
                                  .clamp(0.0, totalW),
                          height: 14,
                          color: palette.hiddenTier,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: _AllocationLegendTile(
                    swatch: palette.decoyTier,
                    label: 'Decoy (T0)',
                    value: PhantomFormatters.formatBytes(
                      allocation.decoyUsedBytes,
                    ),
                    highlighted: activeTier == VolumeTier.decoy,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _AllocationLegendTile(
                    swatch: palette.hiddenTier,
                    label: 'Hidden (T1)',
                    value: PhantomFormatters.formatBytes(
                      allocation.hiddenUsedBytes,
                    ),
                    highlighted: activeTier == VolumeTier.hidden,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _AllocationLegendTile(
                    swatch: palette.unallocatedTier,
                    label: 'Unallocated',
                    value: PhantomFormatters.formatBytes(
                      allocation.unallocatedBytes,
                    ),
                    highlighted: false,
                    subLabel: '${(unallocFrac * 100).toStringAsFixed(0)}%',
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AllocationLegendTile extends StatelessWidget {
  const _AllocationLegendTile({
    required this.swatch,
    required this.label,
    required this.value,
    required this.highlighted,
    this.subLabel,
  });

  final Color swatch;
  final String label;
  final String value;
  final bool highlighted;
  final String? subLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: highlighted
            ? scheme.surfaceContainerHigh
            : scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlighted
              ? scheme.primary.withValues(alpha: 0.6)
              : scheme.outlineVariant,
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: swatch,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subLabel != null ? '$value ($subLabel)' : value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: PhantomTextStyles.tabular(textTheme.labelLarge),
          ),
        ],
      ),
    );
  }
}
