import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/unlock/vault_unlock_screen.dart';
import '../../features/viewer/in_memory_viewer_screen.dart';
import '../../features/workspace/workspace_shell.dart';
import '../providers/vault_providers.dart';
import '../theme/motion_tokens.dart';

/// Listenable bridge notifying [GoRouter] whenever the vault lock state changes.
class _VaultAuthRefreshNotifier extends ChangeNotifier {
  _VaultAuthRefreshNotifier(Ref ref) {
    _subscription = ref.listen<bool>(
      vaultSessionProvider.select((VaultSessionState s) => s.isUnlocked),
      (bool? previous, bool next) {
        if (previous != next) {
          notifyListeners();
        }
      },
    );
  }

  late final ProviderSubscription<bool> _subscription;

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }
}

/// Application router with morph container transitions and automatic lock-guard
/// redirects to `/unlock` whenever the vault is sealed.
final Provider<GoRouter> phantomRouterProvider = Provider<GoRouter>((Ref ref) {
  final refreshNotifier = _VaultAuthRefreshNotifier(ref);
  ref.onDispose(refreshNotifier.dispose);

  final router = GoRouter(
    initialLocation: '/unlock',
    refreshListenable: refreshNotifier,
    redirect: (BuildContext context, GoRouterState state) {
      final isUnlocked = ref.read(vaultSessionProvider).isUnlocked;
      final isUnlockRoute = state.matchedLocation == '/unlock';

      if (!isUnlocked && !isUnlockRoute) {
        return '/unlock';
      }
      if (isUnlocked && isUnlockRoute) {
        return '/home';
      }
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: '/unlock',
        name: 'unlock',
        pageBuilder: (BuildContext context, GoRouterState state) {
          return PhantomMorphPage<void>(
            key: state.pageKey,
            name: 'unlock',
            child: const VaultUnlockScreen(),
          );
        },
      ),
      GoRoute(
        path: '/home',
        name: 'home',
        pageBuilder: (BuildContext context, GoRouterState state) {
          return PhantomMorphPage<void>(
            key: state.pageKey,
            name: 'home',
            child: const WorkspaceShell(),
          );
        },
      ),
      GoRoute(
        path: '/viewer/:entryId',
        name: 'viewer',
        pageBuilder: (BuildContext context, GoRouterState state) {
          final entryId = state.pathParameters['entryId'] ?? '';
          return PhantomMorphPage<void>(
            key: state.pageKey,
            name: 'viewer',
            child: InMemoryViewerScreen(entryId: entryId),
          );
        },
      ),
    ],
  );

  ref.onDispose(router.dispose);
  return router;
});
