import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers/vault_providers.dart';
import '../../app/theme/phantom_colors.dart';
import '../../app/theme/phantom_theme.dart';
import '../../core/models/vault_models.dart';
import '../../l10n/generated/app_localizations.dart';
import '../common/phantom_formatters.dart';

/// Ephemeral In-Memory Document, Image, and Binary Hex Viewer.
///
/// Renders decrypted bytes strictly from a [VolatileFileBuffer] in RAM with
/// zero disk temp files. Automatically zero-fills the buffer on exit/dispose.
class InMemoryViewerScreen extends ConsumerStatefulWidget {
  const InMemoryViewerScreen({super.key, required this.entryId});

  final String entryId;

  @override
  ConsumerState<InMemoryViewerScreen> createState() =>
      _InMemoryViewerScreenState();
}

class _InMemoryViewerScreenState extends ConsumerState<InMemoryViewerScreen> {
  VolatileFileBuffer? _buffer;
  bool _forceHexView = false;

  @override
  void initState() {
    super.initState();
    final existing = ref.read(vaultSessionProvider).activeViewerBuffer;
    if (existing != null &&
        !existing.isDisposed &&
        existing.entry.id == widget.entryId) {
      _buffer = existing;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final loaded = ref
            .read(vaultSessionProvider.notifier)
            .openFileInMemory(widget.entryId);
        if (mounted) {
          setState(() => _buffer = loaded);
        }
      });
    }
  }

  @override
  void dispose() {
    _buffer?.dispose();
    // Schedule provider cleanup safely outside dispose tree lock if still held.
    final container = ProviderScope.containerOf(context, listen: false);
    Future<void>.microtask(() {
      container.read(vaultSessionProvider.notifier).closeInMemoryBuffer();
    });
    super.dispose();
  }

  Future<void> _copyTextToClipboard(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Copied text from volatile RAM buffer to clipboard.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(vaultSessionProvider);
    final buffer = _buffer ?? session.activeViewerBuffer;
    final scheme = Theme.of(context).colorScheme;
    final palette = context.phantomPalette;
    final textTheme = Theme.of(context).textTheme;
    final l10n = AppLocalizations.of(context);

    final isBufferAlive = buffer != null && !buffer.isDisposed;
    final entry = isBufferAlive ? buffer.entry : null;
    final isImage =
        isBufferAlive && PhantomFormatters.isImageEntry(buffer.entry);
    final isText =
        isBufferAlive &&
        !isImage &&
        PhantomFormatters.isTextEntry(buffer.entry, buffer.bytes);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close & Zeroize Buffer',
          onPressed: () {
            _buffer?.dispose();
            ref.read(vaultSessionProvider.notifier).closeInMemoryBuffer();
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
          icon: FaIcon(
            FontAwesomeIcons.arrowLeft,
            size: 16,
            color: scheme.onSurface,
          ),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              entry?.name ?? 'Volatile Buffer',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (entry != null)
              Text(
                '${PhantomFormatters.formatBytes(entry.sizeBytes)} • '
                '${entry.logicalBlocks.length} sectors',
                style: PhantomTextStyles.tabular(textTheme.labelSmall),
              ),
          ],
        ),
        actions: <Widget>[
          if (isText)
            IconButton(
              tooltip: _forceHexView ? 'View as Text' : 'Inspect Hex',
              onPressed: () => setState(() => _forceHexView = !_forceHexView),
              icon: FaIcon(
                _forceHexView
                    ? FontAwesomeIcons.fileLines
                    : FontAwesomeIcons.fileCode,
                size: 16,
                color: scheme.primary,
              ),
            ),
          if (isText && !_forceHexView)
            IconButton(
              tooltip: 'Copy contents',
              onPressed: () {
                final decoded = utf8.decode(buffer.bytes, allowMalformed: true);
                unawaited(_copyTextToClipboard(decoded));
              },
              icon: FaIcon(
                FontAwesomeIcons.copy,
                size: 16,
                color: scheme.primary,
              ),
            ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: palette.verifiedBadgeBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: scheme.primary.withValues(alpha: 0.45)),
            ),
            child: Row(
              children: <Widget>[
                FaIcon(
                  FontAwesomeIcons.shieldHalved,
                  size: 14,
                  color: palette.verifiedBadgeFg,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    l10n?.viewerZeroLeakBanner ??
                        'In-Memory Volatile Buffer • Zero Disk Footprint',
                    style: textTheme.labelMedium?.copyWith(
                      color: palette.verifiedBadgeFg,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: !isBufferAlive
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        FaIcon(
                          FontAwesomeIcons.lock,
                          size: 28,
                          color: scheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Volatile RAM buffer zeroized',
                          style: textTheme.titleMedium,
                        ),
                      ],
                    ),
                  )
                : isImage
                ? _ImageMemoryBody(buffer: buffer)
                : (isText && !_forceHexView)
                ? _TextMemoryBody(buffer: buffer)
                : _HexInspectorBody(buffer: buffer),
          ),
        ],
      ),
    );
  }
}

class _TextMemoryBody extends StatelessWidget {
  const _TextMemoryBody({required this.buffer});

  final VolatileFileBuffer buffer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final content = utf8.decode(buffer.bytes, allowMalformed: true);
    final lineCount = content.isEmpty ? 0 : content.split('\n').length;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      FaIcon(
                        FontAwesomeIcons.fileLines,
                        size: 13,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(buffer.entry.mimeType, style: textTheme.labelMedium),
                    ],
                  ),
                  Text(
                    '$lineCount lines',
                    style: PhantomTextStyles.tabular(textTheme.labelMedium),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: SelectableText(
                  content.isEmpty ? '(Empty encrypted file)' : content,
                  style: PhantomTextStyles.monoCode(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ImageMemoryBody extends StatelessWidget {
  const _ImageMemoryBody({required this.buffer});

  final VolatileFileBuffer buffer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InteractiveViewer(
          minScale: 0.5,
          maxScale: 4.0,
          child: Center(
            child: Image.memory(
              buffer.bytes,
              fit: BoxFit.contain,
              errorBuilder: (context, error, _) => Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    FaIcon(
                      FontAwesomeIcons.fileImage,
                      size: 28,
                      color: scheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Unable to decode image payload in memory.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HexInspectorBody extends StatelessWidget {
  const _HexInspectorBody({required this.buffer});

  final VolatileFileBuffer buffer;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final lines = PhantomFormatters.buildHexLines(buffer.bytes);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      FaIcon(
                        FontAwesomeIcons.microchip,
                        size: 13,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Binary Hex Inspector',
                        style: textTheme.labelMedium,
                      ),
                    ],
                  ),
                  Text(
                    'Showing ${buffer.bytes.length < 4096 ? buffer.bytes.length : 4096} / ${buffer.bytes.length} B',
                    style: PhantomTextStyles.tabular(textTheme.labelSmall),
                  ),
                ],
              ),
            ),
            const Divider(),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.all(14),
                itemCount: lines.length,
                itemBuilder: (context, index) {
                  return Text(
                    lines[index],
                    style: PhantomTextStyles.monoCode(
                      context,
                    ).copyWith(fontSize: 11.5),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
