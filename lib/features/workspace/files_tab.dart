import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';

import '../../app/providers/vault_providers.dart';
import '../../app/theme/motion_tokens.dart';
import '../../app/theme/phantom_theme.dart';
import '../../core/models/vault_models.dart';
import '../common/phantom_formatters.dart';
import 'widgets/segmented_storage_bar.dart';

/// Primary encrypted Files Workspace tab.
///
/// Features an animated segmented storage allocation bar, Font Awesome category
/// filter chips, instant search, directory breadcrumbs, and staggered file
/// cards that morph smoothly into the RAM-only viewer.
class FilesTab extends ConsumerStatefulWidget {
  const FilesTab({super.key});

  @override
  ConsumerState<FilesTab> createState() => _FilesTabState();
}

class _FilesTabState extends ConsumerState<FilesTab> {
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete(VaultEntry entry) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Row(
          children: <Widget>[
            FaIcon(FontAwesomeIcons.trashCan, size: 18, color: scheme.primary),
            const SizedBox(width: 10),
            const Expanded(child: Text('Wipe Entry to Noise?')),
          ],
        ),
        content: Text(
          'All physical sectors backing "${entry.name}" will be overwritten with '
          'fresh CSPRNG noise after updating the encrypted superblock.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Overwrite & Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await ref.read(vaultSessionProvider.notifier).deleteEntry(entry.id);
    }
  }

  void _openEntry(VaultEntry entry) {
    final notifier = ref.read(vaultSessionProvider.notifier);
    if (entry.isDirectory) {
      notifier.openDirectory(entry.id);
      return;
    }
    final buffer = notifier.openFileInMemory(entry.id);
    if (buffer != null && mounted) {
      context.push('/viewer/${entry.id}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(vaultSessionProvider);
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final volume = session.activeVolume;

    return CustomScrollView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: <Widget>[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text('Workspace', style: textTheme.headlineMedium),
                      const SizedBox(height: 6),
                      if (volume != null) TierBadge(tier: volume.tier),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Seal Vault',
                  onPressed: () =>
                      ref.read(vaultSessionProvider.notifier).dismount(),
                  style: IconButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerHigh,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: scheme.outlineVariant),
                    ),
                  ),
                  icon: FaIcon(
                    FontAwesomeIcons.lock,
                    size: 16,
                    color: scheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (session.allocation != null && volume != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
            sliver: SliverToBoxAdapter(
              child: StaggeredEntrance(
                index: 0,
                child: SegmentedStorageBar(
                  allocation: session.allocation!,
                  activeTier: volume.tier,
                ),
              ),
            ),
          ),
        if (session.errorMessage != null)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            sliver: SliverToBoxAdapter(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: scheme.errorContainer,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: scheme.error.withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  children: <Widget>[
                    FaIcon(
                      FontAwesomeIcons.shieldHalved,
                      size: 14,
                      color: scheme.onErrorContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        session.errorMessage!,
                        style: textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          ref.read(vaultSessionProvider.notifier).clearError(),
                      icon: FaIcon(
                        FontAwesomeIcons.xmark,
                        size: 13,
                        color: scheme.onErrorContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          sliver: SliverToBoxAdapter(
            child: TextField(
              controller: _searchController,
              onChanged: (value) =>
                  ref.read(vaultSessionProvider.notifier).setSearchQuery(value),
              decoration: InputDecoration(
                hintText: 'Search encrypted files & notes...',
                prefixIcon: Padding(
                  padding: const EdgeInsets.all(14),
                  child: FaIcon(
                    FontAwesomeIcons.magnifyingGlass,
                    size: 15,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                suffixIcon: session.searchQuery.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchController.clear();
                          ref
                              .read(vaultSessionProvider.notifier)
                              .setSearchQuery('');
                        },
                        icon: FaIcon(
                          FontAwesomeIcons.xmark,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                      )
                    : null,
              ),
            ),
          ),
        ),
        SliverToBoxAdapter(
          child: SizedBox(
            height: 44,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              scrollDirection: Axis.horizontal,
              itemCount: VaultFileCategory.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final category = VaultFileCategory.values[index];
                final isSelected = session.selectedCategory == category;
                return FilterChip(
                  selected: isSelected,
                  avatar: FaIcon(
                    PhantomFormatters.iconForCategory(category),
                    size: 13,
                    color: isSelected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                  label: Text(PhantomFormatters.labelForCategory(category)),
                  onSelected: (_) => ref
                      .read(vaultSessionProvider.notifier)
                      .selectCategory(category),
                );
              },
            ),
          ),
        ),
        if (session.directoryTrail.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            sliver: SliverToBoxAdapter(
              child: _DirectoryBreadcrumbBar(
                trail: session.directoryTrail,
                onNavigateRoot: () => ref
                    .read(vaultSessionProvider.notifier)
                    .openDirectory('root'),
                onNavigateTo: (id) =>
                    ref.read(vaultSessionProvider.notifier).openDirectory(id),
                onNavigateUp: () =>
                    ref.read(vaultSessionProvider.notifier).navigateUp(),
              ),
            ),
          ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
          sliver: SliverToBoxAdapter(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: <Widget>[
                Text(
                  '${session.entries.length} '
                  '${session.entries.length == 1 ? 'entry' : 'entries'}',
                  style: PhantomTextStyles.tabular(textTheme.labelMedium),
                ),
                if (session.multiTierGuardEnabled)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      FaIcon(
                        FontAwesomeIcons.shieldHalved,
                        size: 11,
                        color: scheme.secondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Read-Only Guard Active',
                        style: textTheme.labelSmall?.copyWith(
                          color: scheme.secondary,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        if (session.entries.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
            sliver: SliverToBoxAdapter(
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 36,
                  ),
                  child: Column(
                    children: <Widget>[
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: scheme.outlineVariant),
                        ),
                        child: Center(
                          child: FaIcon(
                            FontAwesomeIcons.folderOpen,
                            size: 22,
                            color: scheme.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        session.searchQuery.isNotEmpty
                            ? 'No matching encrypted entries'
                            : 'This encrypted directory is empty',
                        style: textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Tap + to import files directly into RAM or author an encrypted note.',
                        style: textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
            sliver: SliverList.separated(
              itemCount: session.entries.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final entry = session.entries[index];
                return StaggeredEntrance(
                  key: ValueKey<String>(
                    '${session.currentParentId}-${session.selectedCategory.name}-${entry.id}',
                  ),
                  index: index,
                  child: _VaultEntryCard(
                    entry: entry,
                    onTap: () => _openEntry(entry),
                    onDelete: () => unawaited(_confirmDelete(entry)),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

class _DirectoryBreadcrumbBar extends StatelessWidget {
  const _DirectoryBreadcrumbBar({
    required this.trail,
    required this.onNavigateRoot,
    required this.onNavigateTo,
    required this.onNavigateUp,
  });

  final List<VaultEntry> trail;
  final VoidCallback onNavigateRoot;
  final void Function(String parentId) onNavigateTo;
  final VoidCallback onNavigateUp;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Parent folder',
            onPressed: onNavigateUp,
            icon: FaIcon(
              FontAwesomeIcons.chevronLeft,
              size: 13,
              color: scheme.primary,
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: <Widget>[
                  InkWell(
                    onTap: onNavigateRoot,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Text(
                        'Root',
                        style: textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ),
                  for (final dir in trail) ...<Widget>[
                    FaIcon(
                      FontAwesomeIcons.chevronRight,
                      size: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                    InkWell(
                      onTap: () => onNavigateTo(dir.id),
                      borderRadius: BorderRadius.circular(8),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 4,
                        ),
                        child: Text(
                          dir.name,
                          style: textTheme.labelMedium?.copyWith(
                            color: dir.id == trail.last.id
                                ? scheme.onSurface
                                : scheme.primary,
                            fontWeight: dir.id == trail.last.id
                                ? FontWeight.w600
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VaultEntryCard extends StatelessWidget {
  const _VaultEntryCard({
    required this.entry,
    required this.onTap,
    required this.onDelete,
  });

  final VaultEntry entry;
  final VoidCallback onTap;
  final VoidCallback onDelete;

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
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          child: Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: entry.isDirectory
                      ? scheme.secondaryContainer
                      : scheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: entry.isDirectory
                        ? scheme.primary.withValues(alpha: 0.4)
                        : scheme.outlineVariant,
                  ),
                ),
                child: Center(
                  child: FaIcon(
                    PhantomFormatters.iconForEntry(entry),
                    size: 18,
                    color: entry.isDirectory
                        ? scheme.onSecondaryContainer
                        : scheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      entry.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: textTheme.titleSmall,
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            entry.isDirectory
                                ? 'Encrypted Folder'
                                : PhantomFormatters.formatBytes(
                                    entry.sizeBytes,
                                  ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PhantomTextStyles.tabular(
                              textTheme.bodySmall,
                            ),
                          ),
                        ),
                        Text('  •  ', style: textTheme.bodySmall),
                        Flexible(
                          child: Text(
                            PhantomFormatters.formatTimestamp(entry.modifiedAt),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PhantomTextStyles.tabular(
                              textTheme.bodySmall,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (entry.isFile && entry.logicalBlocks.isNotEmpty)
                Container(
                  margin: const EdgeInsets.only(right: 4),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Text(
                    '${entry.logicalBlocks.length}s',
                    style: PhantomTextStyles.tabular(textTheme.labelSmall),
                  ),
                ),
              IconButton(
                tooltip: 'Delete entry',
                onPressed: onDelete,
                icon: FaIcon(
                  FontAwesomeIcons.trashCan,
                  size: 15,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
