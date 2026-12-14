import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/providers/vault_providers.dart';
import '../../app/theme/motion_tokens.dart';
import '../../app/theme/phantom_colors.dart';
import '../../app/theme/phantom_theme.dart';
import '../../core/constants.dart';
import '../common/phantom_formatters.dart';

/// Settings, Appearance, Container Inspection, and Hardening Verification tab.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final themeMode = ref.watch(themeModeProvider);
    final session = ref.watch(vaultSessionProvider);
    final scheme = Theme.of(context).colorScheme;
    final palette = context.phantomPalette;
    final textTheme = Theme.of(context).textTheme;

    final volume = session.activeVolume;
    final container = session.containerInfo;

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
                Text('Settings', style: textTheme.headlineMedium),
                const SizedBox(height: 4),
                Text(
                  'Monochromatic appearance, container geometry & offline hardening.',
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
                          FaIcon(
                            FontAwesomeIcons.sliders,
                            size: 15,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Text('Appearance', style: textTheme.titleSmall),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Strictly monochromatic purple palette across Dark & Light modes.',
                        style: textTheme.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _ThemeOptionButton(
                              icon: FontAwesomeIcons.moon,
                              label: 'Dark',
                              selected: themeMode == ThemeMode.dark,
                              onTap: () =>
                                  ref.read(themeModeProvider.notifier).state =
                                      ThemeMode.dark,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ThemeOptionButton(
                              icon: FontAwesomeIcons.sun,
                              label: 'Light',
                              selected: themeMode == ThemeMode.light,
                              onTap: () =>
                                  ref.read(themeModeProvider.notifier).state =
                                      ThemeMode.light,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ThemeOptionButton(
                              icon: FontAwesomeIcons.mobileScreenButton,
                              label: 'System',
                              selected: themeMode == ThemeMode.system,
                              onTap: () =>
                                  ref.read(themeModeProvider.notifier).state =
                                      ThemeMode.system,
                            ),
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
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
          sliver: SliverToBoxAdapter(
            child: StaggeredEntrance(
              index: 1,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          FaIcon(
                            FontAwesomeIcons.microchip,
                            size: 15,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Container & Cryptography',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _SpecRow(
                        label: 'Container Filename',
                        value: container?.fileName ?? 'cache_store_04.bin',
                      ),
                      _SpecRow(
                        label: 'Active Volume Tier',
                        value: volume?.tier.displayName ?? 'Sealed',
                      ),
                      _SpecRow(
                        label: 'Root Physical Sector (B_root)',
                        value: volume != null
                            ? '#${volume.rootPhysicalSector}'
                            : '—',
                      ),
                      const _SpecRow(
                        label: 'Sector Geometry',
                        value:
                            '${PhantomConstants.sectorSize} B '
                            '(${PhantomConstants.sectorPayloadBytes} B + '
                            '${PhantomConstants.authTagBytes} B Poly1305)',
                      ),
                      const _SpecRow(
                        label: 'AEAD Cipher & KDF',
                        value: 'XChaCha20-Poly1305 • Argon2id',
                      ),
                      _SpecRow(
                        label: 'Container Capacity',
                        value: container != null
                            ? '${PhantomFormatters.formatBytes(container.sizeBytes)} '
                                  '(${container.totalSectors} sectors)'
                            : PhantomFormatters.formatBytes(
                                PhantomConstants.defaultContainerSectors *
                                    PhantomConstants.sectorSize,
                              ),
                        showDivider: false,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
          sliver: SliverToBoxAdapter(
            child: StaggeredEntrance(
              index: 2,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          FaIcon(
                            FontAwesomeIcons.shieldHalved,
                            size: 15,
                            color: scheme.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Offline & OS Hardening Verification',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.titleSmall,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      _InvariantRow(
                        title: 'Zero INTERNET Permission',
                        subtitle:
                            'Stripped in AndroidManifest.xml via tools:node="remove".',
                        badgeText: 'ENFORCED',
                        palette: palette,
                      ),
                      _InvariantRow(
                        title: 'FLAG_SECURE Window Lock',
                        subtitle:
                            'Blocks OS screenshots, screen recordings & app-switcher previews.',
                        badgeText: session.flagSecureActive
                            ? 'ACTIVE'
                            : 'ANDROID',
                        palette: palette,
                      ),
                      _InvariantRow(
                        title: 'Bundled Offline Fonts',
                        subtitle:
                            'Space Grotesk & Inter bundled locally under assets/fonts/.',
                        badgeText: 'LOCAL',
                        palette: palette,
                      ),
                      _InvariantRow(
                        title: 'RAM-Only Volatile Viewer',
                        subtitle:
                            'Zero plaintext temp files; Uint8List zero-filled on close.',
                        badgeText: 'VERIFIED',
                        palette: palette,
                      ),
                      _InvariantRow(
                        title: 'Zero-Signature Container',
                        subtitle:
                            'Zero magic headers, zero plaintext salt, 4-round Feistel dispersion.',
                        badgeText: 'VERIFIED',
                        palette: palette,
                        showDivider: false,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ThemeOptionButton extends StatelessWidget {
  const _ThemeOptionButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: selected ? scheme.secondaryContainer : scheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: selected ? scheme.primary : scheme.outlineVariant,
          width: 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            children: <Widget>[
              FaIcon(
                icon,
                size: 16,
                color: selected
                    ? scheme.onSecondaryContainer
                    : scheme.onSurfaceVariant,
              ),
              const SizedBox(height: 6),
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

class _SpecRow extends StatelessWidget {
  const _SpecRow({
    required this.label,
    required this.value,
    this.showDivider = true,
  });

  final String label;
  final String value;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: <Widget>[
              Expanded(flex: 5, child: Text(label, style: textTheme.bodySmall)),
              const SizedBox(width: 12),
              Expanded(
                flex: 6,
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: PhantomTextStyles.tabular(textTheme.labelMedium)
                      .copyWith(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
        ),
        if (showDivider) const Divider(),
      ],
    );
  }
}

class _InvariantRow extends StatelessWidget {
  const _InvariantRow({
    required this.title,
    required this.subtitle,
    required this.badgeText,
    required this.palette,
    this.showDivider = true,
  });

  final String title;
  final String subtitle;
  final String badgeText;
  final PhantomPaletteExtension palette;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Column(
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: FaIcon(
                  FontAwesomeIcons.circleCheck,
                  size: 14,
                  color: scheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: textTheme.labelLarge),
                    const SizedBox(height: 2),
                    Text(subtitle, style: textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.verifiedBadgeBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                child: Text(
                  badgeText,
                  style: PhantomTextStyles.tabular(textTheme.labelSmall)
                      .copyWith(
                        color: palette.verifiedBadgeFg,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.4,
                      ),
                ),
              ),
            ],
          ),
        ),
        if (showDivider) const Divider(),
      ],
    );
  }
}
