import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/motion_tokens.dart';
import '../../../app/theme/phantom_colors.dart';

/// Custom-painted concentric biometric ripple emblem that breathes gently at
/// rest, accelerates during Argon2id key derivation, and morphs into an open
/// lock emblem upon authentication.
class BiometricRippleEmblem extends StatefulWidget {
  const BiometricRippleEmblem({
    super.key,
    required this.isDeriving,
    required this.isUnlocked,
    this.onTap,
    this.size = 164,
  });

  final bool isDeriving;
  final bool isUnlocked;
  final VoidCallback? onTap;
  final double size;

  @override
  State<BiometricRippleEmblem> createState() => _BiometricRippleEmblemState();
}

class _BiometricRippleEmblemState extends State<BiometricRippleEmblem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rippleController;

  @override
  void initState() {
    super.initState();
    _rippleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat();
  }

  @override
  void didUpdateWidget(covariant BiometricRippleEmblem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isDeriving != oldWidget.isDeriving) {
      final currentValue = _rippleController.value;
      _rippleController.duration = widget.isDeriving
          ? const Duration(milliseconds: 1150)
          : const Duration(milliseconds: 3200);
      _rippleController
        ..value = currentValue
        ..repeat();
    }
  }

  @override
  void dispose() {
    _rippleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = context.phantomPalette;

    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            RepaintBoundary(
              child: AnimatedBuilder(
                animation: _rippleController,
                builder: (context, _) {
                  return CustomPaint(
                    size: Size.square(widget.size),
                    painter: BiometricRipplePainter(
                      progress: _rippleController.value,
                      isDeriving: widget.isDeriving,
                      isUnlocked: widget.isUnlocked,
                      ringColor: palette.rippleRing,
                      coreColor: palette.rippleCore,
                      borderColor: scheme.outlineVariant,
                    ),
                  );
                },
              ),
            ),
            AnimatedScale(
              scale: widget.isUnlocked
                  ? 1.08
                  : widget.isDeriving
                  ? 0.96
                  : 1.0,
              duration: PhantomMotion.medium,
              curve: PhantomMotion.emphasized,
              child: AnimatedContainer(
                duration: PhantomMotion.medium,
                curve: PhantomMotion.emphasized,
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.isUnlocked
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHigh,
                  border: Border.all(
                    color: widget.isDeriving || widget.isUnlocked
                        ? scheme.primary
                        : scheme.outlineVariant,
                    width: 1.25,
                  ),
                ),
                child: Center(
                  child: AnimatedSwitcher(
                    duration: PhantomMotion.short,
                    switchInCurve: PhantomMotion.emphasizedDecelerate,
                    switchOutCurve: PhantomMotion.emphasizedAccelerate,
                    transitionBuilder: (child, animation) {
                      return ScaleTransition(
                        scale: Tween<double>(
                          begin: 0.72,
                          end: 1.0,
                        ).animate(animation),
                        child: FadeTransition(opacity: animation, child: child),
                      );
                    },
                    child: widget.isUnlocked
                        ? FaIcon(
                            FontAwesomeIcons.lockOpen,
                            key: const ValueKey<String>('unlocked'),
                            size: 26,
                            color: scheme.onPrimaryContainer,
                          )
                        : widget.isDeriving
                        ? FaIcon(
                            FontAwesomeIcons.key,
                            key: const ValueKey<String>('deriving'),
                            size: 25,
                            color: scheme.primary,
                          )
                        : FaIcon(
                            FontAwesomeIcons.fingerprint,
                            key: const ValueKey<String>('sealed'),
                            size: 28,
                            color: scheme.primary,
                          ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paints concentric breathing and sweeping cryptographic arcs with crisp
/// hairline geometry and zero neon outer blur.
class BiometricRipplePainter extends CustomPainter {
  BiometricRipplePainter({
    required this.progress,
    required this.isDeriving,
    required this.isUnlocked,
    required this.ringColor,
    required this.coreColor,
    required this.borderColor,
  });

  final double progress;
  final bool isDeriving;
  final bool isUnlocked;
  final Color ringColor;
  final Color coreColor;
  final Color borderColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.shortestSide / 2 - 4;
    const minRadius = 38.0;

    // 3 concentric expanding ripples with smooth sine fade.
    const ringCount = 3;
    for (var i = 0; i < ringCount; i++) {
      final phase = (progress + (i / ringCount)) % 1.0;
      final radius = minRadius + (maxRadius - minRadius) * phase;
      final alpha = math.sin(phase * math.pi) * (isDeriving ? 0.42 : 0.24);

      final ringPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isDeriving ? 1.5 : 1.1
        ..color = (isUnlocked ? coreColor : ringColor).withValues(
          alpha: alpha.clamp(0.0, 1.0),
        );

      canvas.drawCircle(center, radius, ringPaint);
    }

    // Subtle static inner calibration track.
    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = borderColor.withValues(alpha: 0.55);
    canvas.drawCircle(center, minRadius + 14, trackPaint);

    // Sweeping orbital arc when deriving keys.
    if (isDeriving) {
      final sweepPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..color = coreColor.withValues(alpha: 0.9);
      final startAngle = progress * math.pi * 2;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: minRadius + 14),
        startAngle,
        math.pi * 0.72,
        false,
        sweepPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant BiometricRipplePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isDeriving != isDeriving ||
        oldDelegate.isUnlocked != isUnlocked ||
        oldDelegate.ringColor != ringColor ||
        oldDelegate.coreColor != coreColor;
  }
}
