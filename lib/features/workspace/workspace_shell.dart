import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';

import '../../app/providers/vault_providers.dart';
import '../../app/theme/motion_tokens.dart';
import '../../l10n/generated/app_localizations.dart';
import '../security/security_screen.dart';
import '../settings/settings_screen.dart';
import 'files_tab.dart';
import 'widgets/create_item_sheet.dart';

/// Main unlocked workspace shell hosting the Material 3 bottom `NavigationBar`,
/// horizontal shared-axis tab transitions, expressive Files FAB, and OS
/// lifecycle auto-lock observer.
class WorkspaceShell extends ConsumerStatefulWidget {
  const WorkspaceShell({super.key});

  @override
  ConsumerState<WorkspaceShell> createState() => _WorkspaceShellState();
}

class _WorkspaceShellState extends ConsumerState<WorkspaceShell>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  int _previousIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(vaultSessionProvider.notifier).onAppLifecycleChanged(state);
  }

  Future<void> _openCreateSheet() async {
    unawaited(HapticFeedback.selectionClick());
    final action = await CreateItemSheet.show(context);
    if (!mounted || action == null) return;

    final notifier = ref.read(vaultSessionProvider.notifier);
    switch (action) {
      case ImportFileAction():
        await notifier.importFile(
          name: action.name,
          bytes: action.bytes,
          mimeType: action.mimeType,
        );
      case CreateNoteAction():
        await notifier.createNote(name: action.name, content: action.content);
      case CreateFolderAction():
        await notifier.createFolder(action.name);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context);
    final reverse = _selectedIndex < _previousIndex;

    final Widget activeTab = switch (_selectedIndex) {
      0 => const FilesTab(key: ValueKey<int>(0)),
      1 => const SecurityScreen(key: ValueKey<int>(1)),
      _ => const SettingsScreen(key: ValueKey<int>(2)),
    };

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) =>
          ref.read(vaultSessionProvider.notifier).recordUserActivity(),
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: PhantomSharedAxisTransition(
            reverse: reverse,
            child: activeTab,
          ),
        ),
        floatingActionButton: AnimatedSwitcher(
          duration: PhantomMotion.short,
          switchInCurve: PhantomMotion.emphasizedDecelerate,
          switchOutCurve: PhantomMotion.emphasizedAccelerate,
          transitionBuilder: (child, animation) => ScaleTransition(
            scale: animation,
            child: FadeTransition(opacity: animation, child: child),
          ),
          child: _selectedIndex == 0
              ? FloatingActionButton(
                  key: const ValueKey<String>('files_fab'),
                  tooltip: 'Add encrypted file, note, or folder',
                  onPressed: () => unawaited(_openCreateSheet()),
                  child: const FaIcon(FontAwesomeIcons.plus, size: 19),
                )
              : const SizedBox.shrink(key: ValueKey<String>('no_fab')),
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(color: scheme.outlineVariant, width: 1),
            ),
          ),
          child: NavigationBar(
            selectedIndex: _selectedIndex,
            onDestinationSelected: (int index) {
              if (index == _selectedIndex) return;
              unawaited(HapticFeedback.selectionClick());
              setState(() {
                _previousIndex = _selectedIndex;
                _selectedIndex = index;
              });
            },
            destinations: <NavigationDestination>[
              NavigationDestination(
                icon: FaIcon(
                  FontAwesomeIcons.folderOpen,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                selectedIcon: FaIcon(
                  FontAwesomeIcons.folderOpen,
                  size: 18,
                  color: scheme.onSecondaryContainer,
                ),
                label: l10n?.navFiles ?? 'Files',
              ),
              NavigationDestination(
                icon: FaIcon(
                  FontAwesomeIcons.shieldHalved,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                selectedIcon: FaIcon(
                  FontAwesomeIcons.shieldHalved,
                  size: 18,
                  color: scheme.onSecondaryContainer,
                ),
                label: l10n?.navSecurity ?? 'Security',
              ),
              NavigationDestination(
                icon: FaIcon(
                  FontAwesomeIcons.sliders,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                selectedIcon: FaIcon(
                  FontAwesomeIcons.sliders,
                  size: 18,
                  color: scheme.onSecondaryContainer,
                ),
                label: l10n?.navSettings ?? 'Settings',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
