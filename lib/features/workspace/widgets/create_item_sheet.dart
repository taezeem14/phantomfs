import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../../app/theme/phantom_theme.dart';

/// Result returned when the user chooses an action in [CreateItemSheet].
sealed class CreateItemResult {
  const CreateItemResult();
}

final class ImportFileAction extends CreateItemResult {
  const ImportFileAction({
    required this.name,
    required this.bytes,
    this.mimeType,
  });

  final String name;
  final Uint8List bytes;
  final String? mimeType;
}

final class CreateNoteAction extends CreateItemResult {
  const CreateNoteAction({required this.name, required this.content});

  final String name;
  final String content;
}

final class CreateFolderAction extends CreateItemResult {
  const CreateFolderAction({required this.name});

  final String name;
}

/// Modal bottom sheet launched from the Workspace Expressive FAB.
///
/// Supports:
/// - Importing a file directly into volatile RAM (`withData: true`) before
///   encrypting into dispersed 4096-byte sectors.
/// - Creating an encrypted Markdown/text note directly in RAM.
/// - Creating a nested encrypted folder.
class CreateItemSheet extends StatefulWidget {
  const CreateItemSheet({super.key});

  static Future<CreateItemResult?> show(BuildContext context) {
    return showModalBottomSheet<CreateItemResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const CreateItemSheet(),
    );
  }

  @override
  State<CreateItemSheet> createState() => _CreateItemSheetState();
}

enum _SheetMode { menu, note, folder }

class _CreateItemSheetState extends State<CreateItemSheet> {
  _SheetMode _mode = _SheetMode.menu;
  bool _isPicking = false;
  String? _statusMessage;

  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _noteBodyController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _noteBodyController.dispose();
    super.dispose();
  }

  Future<void> _pickFileInMemory() async {
    if (_isPicking) return;
    setState(() {
      _isPicking = true;
      _statusMessage = null;
    });
    try {
      final result = await FilePicker.platform.pickFiles(
        withData: true,
        withReadStream: false,
        allowMultiple: false,
      );
      if (!mounted) return;
      if (result == null || result.files.isEmpty) {
        setState(() => _isPicking = false);
        return;
      }
      final picked = result.files.first;
      final bytes = picked.bytes;
      if (bytes == null) {
        setState(() {
          _isPicking = false;
          _statusMessage =
              'Could not load file into RAM buffer. Try a smaller file.';
        });
        return;
      }
      Navigator.of(context).pop(
        ImportFileAction(
          name: picked.name,
          bytes: Uint8List.fromList(bytes),
          mimeType: _inferMimeType(picked.name),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isPicking = false;
        _statusMessage = 'File import cancelled or unavailable ($error).';
      });
    }
  }

  String _inferMimeType(String filename) {
    final lower = filename.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.md')) return 'text/markdown';
    if (lower.endsWith('.txt') || lower.endsWith('.log')) return 'text/plain';
    if (lower.endsWith('.json')) return 'application/json';
    if (lower.endsWith('.zip')) return 'application/zip';
    if (lower.endsWith('.pdf')) return 'application/pdf';
    return 'application/octet-stream';
  }

  void _submitNote() {
    final rawName = _nameController.text.trim();
    if (rawName.isEmpty) {
      setState(() => _statusMessage = 'Enter a filename for this note.');
      return;
    }
    final normalized = rawName.contains('.') ? rawName : '$rawName.md';
    Navigator.of(context).pop(
      CreateNoteAction(name: normalized, content: _noteBodyController.text),
    );
  }

  void _submitFolder() {
    final rawName = _nameController.text.trim();
    if (rawName.isEmpty) {
      setState(() => _statusMessage = 'Enter a folder name.');
      return;
    }
    Navigator.of(context).pop(CreateFolderAction(name: rawName));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: scheme.outlineVariant,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: <Widget>[
              if (_mode != _SheetMode.menu)
                IconButton(
                  onPressed: () {
                    setState(() {
                      _mode = _SheetMode.menu;
                      _statusMessage = null;
                    });
                  },
                  icon: FaIcon(
                    FontAwesomeIcons.arrowLeft,
                    size: 16,
                    color: scheme.onSurface,
                  ),
                ),
              Expanded(
                child: Text(switch (_mode) {
                  _SheetMode.menu => 'Add to Encrypted Volume',
                  _SheetMode.note => 'New Encrypted Note',
                  _SheetMode.folder => 'New Encrypted Folder',
                }, style: textTheme.titleLarge),
              ),
              IconButton(
                onPressed: () => Navigator.of(context).pop(),
                icon: FaIcon(
                  FontAwesomeIcons.xmark,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_statusMessage != null) ...<Widget>[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: scheme.error.withValues(alpha: 0.45)),
              ),
              child: Text(
                _statusMessage!,
                style: textTheme.bodySmall?.copyWith(
                  color: scheme.onErrorContainer,
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (_mode == _SheetMode.menu) ...<Widget>[
            _ActionOptionCard(
              icon: FontAwesomeIcons.fileImport,
              title: 'Import File into RAM',
              subtitle:
                  'Streams bytes straight to XChaCha20-Poly1305 sectors with zero temp files.',
              trailing: _isPicking
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : null,
              onTap: _pickFileInMemory,
            ),
            const SizedBox(height: 10),
            _ActionOptionCard(
              icon: FontAwesomeIcons.fileCirclePlus,
              title: 'Create Encrypted Note',
              subtitle:
                  'Author Markdown or plaintext notes sealed inside Feistel-dispersed blocks.',
              onTap: () {
                _nameController.clear();
                _noteBodyController.clear();
                setState(() {
                  _mode = _SheetMode.note;
                  _statusMessage = null;
                });
              },
            ),
            const SizedBox(height: 10),
            _ActionOptionCard(
              icon: FontAwesomeIcons.folderPlus,
              title: 'New Folder',
              subtitle:
                  'Organize files inside the Copy-on-Write encrypted directory tree.',
              onTap: () {
                _nameController.clear();
                setState(() {
                  _mode = _SheetMode.folder;
                  _statusMessage = null;
                });
              },
            ),
          ] else if (_mode == _SheetMode.note) ...<Widget>[
            TextField(
              controller: _nameController,
              autofocus: true,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Note filename',
                hintText: 'field-notes.md',
                prefixIcon: Padding(
                  padding: EdgeInsets.all(14),
                  child: FaIcon(FontAwesomeIcons.fileLines, size: 16),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteBodyController,
              maxLines: 6,
              minLines: 4,
              style: PhantomTextStyles.monoCode(context),
              decoration: const InputDecoration(
                labelText: 'Encrypted contents',
                hintText:
                    'Stored exclusively inside authenticated 4096 B sectors...',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _submitNote,
              icon: const FaIcon(FontAwesomeIcons.lock, size: 15),
              label: const Text('Encrypt & Save Note'),
            ),
          ] else ...<Widget>[
            TextField(
              controller: _nameController,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _submitFolder(),
              decoration: const InputDecoration(
                labelText: 'Folder name',
                hintText: 'Key Backups',
                prefixIcon: Padding(
                  padding: EdgeInsets.all(14),
                  child: FaIcon(FontAwesomeIcons.folder, size: 16),
                ),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _submitFolder,
              icon: const FaIcon(FontAwesomeIcons.folderPlus, size: 15),
              label: const Text('Create Folder'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ActionOptionCard extends StatelessWidget {
  const _ActionOptionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Material(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: scheme.outlineVariant, width: 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.35),
                  ),
                ),
                child: Center(
                  child: FaIcon(
                    icon,
                    size: 18,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(title, style: textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(subtitle, style: textTheme.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing ??
                  FaIcon(
                    FontAwesomeIcons.chevronRight,
                    size: 13,
                    color: scheme.onSurfaceVariant,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
