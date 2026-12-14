import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:intl/intl.dart';

import '../../app/theme/phantom_colors.dart';
import '../../app/theme/phantom_theme.dart';
import '../../core/models/vault_models.dart';

/// Pure presentation helpers for file metadata, tabular formatting, and
/// Font Awesome iconography.
abstract final class PhantomFormatters {
  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KiB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MiB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GiB';
  }

  static String formatTimestamp(DateTime utcTime) {
    final local = utcTime.toLocal();
    return DateFormat('MMM d, HH:mm').format(local);
  }

  static String formatFullDate(DateTime utcTime) {
    final local = utcTime.toLocal();
    return DateFormat('yyyy-MM-dd HH:mm:ss').format(local);
  }

  static IconData iconForEntry(VaultEntry entry) {
    if (entry.isDirectory) return FontAwesomeIcons.folder;
    final lower = entry.name.toLowerCase();
    final mime = entry.mimeType.toLowerCase();

    if (mime.startsWith('image/') ||
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp') ||
        lower.endsWith('.gif')) {
      return FontAwesomeIcons.fileImage;
    }
    if (lower.endsWith('.zip') ||
        lower.endsWith('.tar') ||
        lower.endsWith('.gz') ||
        lower.endsWith('.7z') ||
        lower.endsWith('.rar') ||
        lower.endsWith('.bin') ||
        entry.category == VaultFileCategory.archives) {
      return FontAwesomeIcons.fileZipper;
    }
    if (lower.endsWith('.dart') ||
        lower.endsWith('.py') ||
        lower.endsWith('.rs') ||
        lower.endsWith('.c') ||
        lower.endsWith('.h') ||
        lower.endsWith('.json') ||
        lower.endsWith('.yaml') ||
        lower.endsWith('.yml') ||
        lower.endsWith('.xml') ||
        lower.endsWith('.kt') ||
        lower.endsWith('.js') ||
        lower.endsWith('.ts') ||
        entry.category == VaultFileCategory.source) {
      return FontAwesomeIcons.fileCode;
    }
    if (entry.category == VaultFileCategory.projects) {
      return FontAwesomeIcons.diagramProject;
    }
    if (lower.endsWith('.md') ||
        lower.endsWith('.txt') ||
        lower.endsWith('.log') ||
        lower.endsWith('.csv') ||
        mime.startsWith('text/')) {
      return FontAwesomeIcons.fileLines;
    }
    return FontAwesomeIcons.fileShield;
  }

  static IconData iconForCategory(VaultFileCategory category) {
    switch (category) {
      case VaultFileCategory.all:
        return FontAwesomeIcons.layerGroup;
      case VaultFileCategory.documents:
        return FontAwesomeIcons.fileLines;
      case VaultFileCategory.projects:
        return FontAwesomeIcons.diagramProject;
      case VaultFileCategory.source:
        return FontAwesomeIcons.fileCode;
      case VaultFileCategory.archives:
        return FontAwesomeIcons.fileZipper;
    }
  }

  static String labelForCategory(VaultFileCategory category) {
    switch (category) {
      case VaultFileCategory.all:
        return 'All';
      case VaultFileCategory.documents:
        return 'Documents';
      case VaultFileCategory.projects:
        return 'Projects';
      case VaultFileCategory.source:
        return 'Source';
      case VaultFileCategory.archives:
        return 'Archives';
    }
  }

  static bool isImageEntry(VaultEntry entry) {
    final lower = entry.name.toLowerCase();
    final mime = entry.mimeType.toLowerCase();
    return mime.startsWith('image/') ||
        lower.endsWith('.png') ||
        lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.webp');
  }

  static bool isTextEntry(VaultEntry entry, Uint8List bytes) {
    final lower = entry.name.toLowerCase();
    final mime = entry.mimeType.toLowerCase();
    if (mime.startsWith('text/') ||
        mime == 'application/json' ||
        mime == 'application/xml' ||
        lower.endsWith('.txt') ||
        lower.endsWith('.md') ||
        lower.endsWith('.json') ||
        lower.endsWith('.yaml') ||
        lower.endsWith('.yml') ||
        lower.endsWith('.dart') ||
        lower.endsWith('.py') ||
        lower.endsWith('.rs') ||
        lower.endsWith('.kt') ||
        lower.endsWith('.csv') ||
        lower.endsWith('.log')) {
      return true;
    }
    if (bytes.isEmpty) return true;
    final inspectLen = bytes.length < 512 ? bytes.length : 512;
    var nonPrintable = 0;
    for (var i = 0; i < inspectLen; i++) {
      final b = bytes[i];
      if (b == 0) return false;
      if (b < 0x09 || (b > 0x0D && b < 0x20)) {
        nonPrintable++;
      }
    }
    return nonPrintable / inspectLen < 0.08;
  }

  /// Generates clean formatted hex + ASCII dump lines for binary files.
  static List<String> buildHexLines(Uint8List bytes, {int maxBytes = 4096}) {
    final length = bytes.length < maxBytes ? bytes.length : maxBytes;
    final lines = <String>[];
    for (var offset = 0; offset < length; offset += 16) {
      final hexBuf = StringBuffer();
      final asciiBuf = StringBuffer();
      final end = (offset + 16) < length ? offset + 16 : length;
      for (var i = offset; i < offset + 16; i++) {
        if (i < end) {
          final value = bytes[i];
          hexBuf.write(value.toRadixString(16).padLeft(2, '0').toUpperCase());
          asciiBuf.write(
            (value >= 0x20 && value <= 0x7E) ? String.fromCharCode(value) : '.',
          );
        } else {
          hexBuf.write('  ');
          asciiBuf.write(' ');
        }
        if (i % 2 == 1) hexBuf.write(' ');
      }
      final addr = offset.toRadixString(16).padLeft(6, '0').toUpperCase();
      lines.add('$addr  $hexBuf  |$asciiBuf|');
    }
    return lines;
  }
}

/// Compact monochromatic purple pill identifying the mounted volume tier.
class TierBadge extends StatelessWidget {
  const TierBadge({super.key, required this.tier, this.compact = false});

  final VolumeTier tier;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final palette = context.phantomPalette;

    final (IconData icon, String label, Color accent) = switch (tier) {
      VolumeTier.decoy => (
        FontAwesomeIcons.shieldHalved,
        compact ? 'Tier 0' : 'Decoy • Tier 0',
        palette.decoyTier,
      ),
      VolumeTier.hidden => (
        FontAwesomeIcons.userSecret,
        compact ? 'Tier 1' : 'Hidden • Tier 1',
        palette.hiddenTier,
      ),
      VolumeTier.duress => (
        FontAwesomeIcons.ban,
        compact ? 'Duress' : 'Duress Tier',
        palette.duressTier,
      ),
    };

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 10 : 12,
        vertical: compact ? 5 : 6,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: accent.withValues(alpha: 0.55), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          FaIcon(icon, size: compact ? 11 : 12, color: accent),
          const SizedBox(width: 6),
          Text(
            label,
            style: PhantomTextStyles.tabular(
              Theme.of(context).textTheme.labelMedium,
            ).copyWith(color: scheme.onSurface, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}
