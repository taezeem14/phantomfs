import 'package:flutter/material.dart';

import '../../../app/theme/motion_tokens.dart';
import '../../../app/theme/phantom_colors.dart';

/// Animated 32-bar monochromatic purple Shannon entropy histogram chart.
///
/// Renders normalized byte frequency buckets (`0x00..0xFF`) with a subtle
/// ideal-uniformity dashed baseline to visualize CSPRNG-indistinguishable
/// ciphertext dispersion.
class EntropyDistributionChart extends StatelessWidget {
  const EntropyDistributionChart({
    super.key,
    required this.buckets,
    this.height = 112,
  });

  /// Normalized bucket heights in `[0.0, 1.0]`, typically 32 buckets.
  final List<double> buckets;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = context.phantomPalette;

    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: PhantomMotion.long,
      curve: PhantomMotion.emphasizedDecelerate,
      builder: (context, progress, _) {
        return RepaintBoundary(
          child: SizedBox(
            height: height,
            width: double.infinity,
            child: CustomPaint(
              painter: _EntropyBarsPainter(
                buckets: buckets,
                progress: progress,
                baseColor: palette.entropyBarBase,
                peakColor: palette.entropyBarPeak,
                guideColor: scheme.outlineVariant,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EntropyBarsPainter extends CustomPainter {
  _EntropyBarsPainter({
    required this.buckets,
    required this.progress,
    required this.baseColor,
    required this.peakColor,
    required this.guideColor,
  });

  final List<double> buckets;
  final double progress;
  final Color baseColor;
  final Color peakColor;
  final Color guideColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (buckets.isEmpty) return;

    // Subtle ideal uniform expectation line near 85% height.
    final guideY = size.height * 0.18;
    final guidePaint = Paint()
      ..color = guideColor.withValues(alpha: 0.7)
      ..strokeWidth = 1.0;
    const dashWidth = 5.0;
    const dashGap = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(
        Offset(x, guideY),
        Offset((x + dashWidth).clamp(0.0, size.width), guideY),
        guidePaint,
      );
      x += dashWidth + dashGap;
    }

    final count = buckets.length;
    const gap = 3.0;
    final barWidth = ((size.width - gap * (count - 1)) / count).clamp(
      2.0,
      18.0,
    );

    for (var i = 0; i < count; i++) {
      final raw = buckets[i].clamp(0.06, 1.0);
      final animatedHeight = (size.height - 6) * raw * progress;
      final left = i * (barWidth + gap);
      final top = size.height - animatedHeight;
      final rect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, top, barWidth, animatedHeight),
        topLeft: const Radius.circular(4),
        topRight: const Radius.circular(4),
        bottomLeft: const Radius.circular(2),
        bottomRight: const Radius.circular(2),
      );

      final barColor = Color.lerp(baseColor, peakColor, raw) ?? baseColor;
      final paint = Paint()..color = barColor;
      canvas.drawRRect(rect, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _EntropyBarsPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.buckets != buckets ||
        oldDelegate.baseColor != baseColor ||
        oldDelegate.peakColor != peakColor;
  }
}
