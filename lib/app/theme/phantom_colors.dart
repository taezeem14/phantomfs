import 'package:flutter/material.dart';

/// Monochromatic purple palette tokens grounded in `design.googleapis.com/mcp`.
///
/// Strictly monochromatic purple across every role — including error, panic,
/// and status accents — with zero yellow, amber, orange, or rainbow hues.
abstract final class PhantomColors {
  static const ColorScheme darkColorScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFD0BCFF),
    onPrimary: Color(0xFF17004A),
    primaryContainer: Color(0xFF5E35B1),
    onPrimaryContainer: Color(0xFFF4EEFF),
    secondary: Color(0xFF9A7BFF),
    onSecondary: Color(0xFF1A0047),
    secondaryContainer: Color(0xFF38246B),
    onSecondaryContainer: Color(0xFFE9DFFF),
    tertiary: Color(0xFFB79CFF),
    onTertiary: Color(0xFF1F005A),
    tertiaryContainer: Color(0xFF4B2E8E),
    onTertiaryContainer: Color(0xFFF2E9FF),
    error: Color(0xFFE2C4FF),
    onError: Color(0xFF24004A),
    errorContainer: Color(0xFF4A1D7A),
    onErrorContainer: Color(0xFFF6EBFF),
    surface: Color(0xFF0C0914),
    onSurface: Color(0xFFEDE7F8),
    surfaceDim: Color(0xFF0C0914),
    surfaceBright: Color(0xFF2E2447),
    surfaceContainerLowest: Color(0xFF07050C),
    surfaceContainerLow: Color(0xFF151022),
    surfaceContainer: Color(0xFF1F1830),
    surfaceContainerHigh: Color(0xFF2A2140),
    surfaceContainerHighest: Color(0xFF352A4F),
    onSurfaceVariant: Color(0xFFB3A7CC),
    outline: Color(0xFF7A6F99),
    outlineVariant: Color(0xFF3E335C),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFFFDF7FF),
    onInverseSurface: Color(0xFF1E1730),
    inversePrimary: Color(0xFF6834EB),
    surfaceTint: Color(0xFFD0BCFF),
  );

  static const ColorScheme lightColorScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF6834EB),
    onPrimary: Color(0xFFFDF7FF),
    primaryContainer: Color(0xFFE5D8FF),
    onPrimaryContainer: Color(0xFF1F005C),
    secondary: Color(0xFF5E35B1),
    onSecondary: Color(0xFFFDF7FF),
    secondaryContainer: Color(0xFFEDE2FF),
    onSecondaryContainer: Color(0xFF260D5C),
    tertiary: Color(0xFF7C4DFF),
    onTertiary: Color(0xFFFDF7FF),
    tertiaryContainer: Color(0xFFDDD1FF),
    onTertiaryContainer: Color(0xFF21005E),
    error: Color(0xFF5B1FA8),
    onError: Color(0xFFFDF7FF),
    errorContainer: Color(0xFFEDE0FF),
    onErrorContainer: Color(0xFF2B0859),
    surface: Color(0xFFFDF7FF),
    onSurface: Color(0xFF241C33),
    surfaceDim: Color(0xFFDED8E3),
    surfaceBright: Color(0xFFFDF7FF),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFF8F1FD),
    surfaceContainer: Color(0xFFF2EBF7),
    surfaceContainerHigh: Color(0xFFECE6F1),
    surfaceContainerHighest: Color(0xFFE4DCEB),
    onSurfaceVariant: Color(0xFF5B526E),
    outline: Color(0xFF7D7490),
    outlineVariant: Color(0xFFC9BEDB),
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: Color(0xFF151022),
    onInverseSurface: Color(0xFFEDE7F8),
    inversePrimary: Color(0xFFD0BCFF),
    surfaceTint: Color(0xFF6834EB),
  );
}

/// Tonal domain colors for multi-tier storage, entropy visualizations,
/// biometric ripples, and tactile panic controls.
@immutable
class PhantomPaletteExtension extends ThemeExtension<PhantomPaletteExtension> {
  const PhantomPaletteExtension({
    required this.decoyTier,
    required this.hiddenTier,
    required this.unallocatedTier,
    required this.duressTier,
    required this.entropyBarBase,
    required this.entropyBarPeak,
    required this.rippleCore,
    required this.rippleRing,
    required this.panicSurface,
    required this.panicBorder,
    required this.panicForeground,
    required this.verifiedBadgeBg,
    required this.verifiedBadgeFg,
  });

  final Color decoyTier;
  final Color hiddenTier;
  final Color unallocatedTier;
  final Color duressTier;
  final Color entropyBarBase;
  final Color entropyBarPeak;
  final Color rippleCore;
  final Color rippleRing;
  final Color panicSurface;
  final Color panicBorder;
  final Color panicForeground;
  final Color verifiedBadgeBg;
  final Color verifiedBadgeFg;

  static const PhantomPaletteExtension dark = PhantomPaletteExtension(
    decoyTier: Color(0xFF7C4DFF),
    hiddenTier: Color(0xFFD0BCFF),
    unallocatedTier: Color(0xFF2B2142),
    duressTier: Color(0xFF9A7BFF),
    entropyBarBase: Color(0xFF6238BF),
    entropyBarPeak: Color(0xFFD8C6FF),
    rippleCore: Color(0xFF9A7BFF),
    rippleRing: Color(0xFF5E35B1),
    panicSurface: Color(0xFF331559),
    panicBorder: Color(0xFF9A7BFF),
    panicForeground: Color(0xFFF6EBFF),
    verifiedBadgeBg: Color(0xFF271B47),
    verifiedBadgeFg: Color(0xFFD8C6FF),
  );

  static const PhantomPaletteExtension light = PhantomPaletteExtension(
    decoyTier: Color(0xFF6834EB),
    hiddenTier: Color(0xFF9A7BFF),
    unallocatedTier: Color(0xFFDED4EC),
    duressTier: Color(0xFF5E35B1),
    entropyBarBase: Color(0xFF8C69F0),
    entropyBarPeak: Color(0xFF4F1EC9),
    rippleCore: Color(0xFF6834EB),
    rippleRing: Color(0xFF9A7BFF),
    panicSurface: Color(0xFFEBE0FF),
    panicBorder: Color(0xFF6834EB),
    panicForeground: Color(0xFF2A0959),
    verifiedBadgeBg: Color(0xFFEDE4FF),
    verifiedBadgeFg: Color(0xFF4A1D96),
  );

  @override
  PhantomPaletteExtension copyWith({
    Color? decoyTier,
    Color? hiddenTier,
    Color? unallocatedTier,
    Color? duressTier,
    Color? entropyBarBase,
    Color? entropyBarPeak,
    Color? rippleCore,
    Color? rippleRing,
    Color? panicSurface,
    Color? panicBorder,
    Color? panicForeground,
    Color? verifiedBadgeBg,
    Color? verifiedBadgeFg,
  }) {
    return PhantomPaletteExtension(
      decoyTier: decoyTier ?? this.decoyTier,
      hiddenTier: hiddenTier ?? this.hiddenTier,
      unallocatedTier: unallocatedTier ?? this.unallocatedTier,
      duressTier: duressTier ?? this.duressTier,
      entropyBarBase: entropyBarBase ?? this.entropyBarBase,
      entropyBarPeak: entropyBarPeak ?? this.entropyBarPeak,
      rippleCore: rippleCore ?? this.rippleCore,
      rippleRing: rippleRing ?? this.rippleRing,
      panicSurface: panicSurface ?? this.panicSurface,
      panicBorder: panicBorder ?? this.panicBorder,
      panicForeground: panicForeground ?? this.panicForeground,
      verifiedBadgeBg: verifiedBadgeBg ?? this.verifiedBadgeBg,
      verifiedBadgeFg: verifiedBadgeFg ?? this.verifiedBadgeFg,
    );
  }

  @override
  PhantomPaletteExtension lerp(
    covariant ThemeExtension<PhantomPaletteExtension>? other,
    double t,
  ) {
    if (other is! PhantomPaletteExtension) return this;
    return PhantomPaletteExtension(
      decoyTier: Color.lerp(decoyTier, other.decoyTier, t)!,
      hiddenTier: Color.lerp(hiddenTier, other.hiddenTier, t)!,
      unallocatedTier: Color.lerp(unallocatedTier, other.unallocatedTier, t)!,
      duressTier: Color.lerp(duressTier, other.duressTier, t)!,
      entropyBarBase: Color.lerp(entropyBarBase, other.entropyBarBase, t)!,
      entropyBarPeak: Color.lerp(entropyBarPeak, other.entropyBarPeak, t)!,
      rippleCore: Color.lerp(rippleCore, other.rippleCore, t)!,
      rippleRing: Color.lerp(rippleRing, other.rippleRing, t)!,
      panicSurface: Color.lerp(panicSurface, other.panicSurface, t)!,
      panicBorder: Color.lerp(panicBorder, other.panicBorder, t)!,
      panicForeground: Color.lerp(panicForeground, other.panicForeground, t)!,
      verifiedBadgeBg: Color.lerp(verifiedBadgeBg, other.verifiedBadgeBg, t)!,
      verifiedBadgeFg: Color.lerp(verifiedBadgeFg, other.verifiedBadgeFg, t)!,
    );
  }
}

extension PhantomPaletteContext on BuildContext {
  PhantomPaletteExtension get phantomPalette =>
      Theme.of(this).extension<PhantomPaletteExtension>() ??
      PhantomPaletteExtension.dark;
}
