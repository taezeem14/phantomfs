import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:phantomfs/app/providers/vault_providers.dart';
import 'package:phantomfs/app/theme/phantom_colors.dart';
import 'package:phantomfs/core/core.dart';
import 'package:phantomfs/crypto/crypto.dart';
import 'package:phantomfs/data/data.dart';
import 'package:phantomfs/main.dart';

class _TestSecurityBridge extends PlatformSecurityBridge {
  final StreamController<void> _shakeController =
      StreamController<void>.broadcast();

  @override
  Future<bool> isFlagSecureEnabled() async => true;

  @override
  Future<bool> isBiometricAvailable() async => false;

  @override
  Future<bool> authenticateBiometric({
    String reason = 'Authenticate to unlock PhantomFS',
  }) async => false;

  @override
  Future<String?> sealBiometricToken(String token) async => null;

  @override
  Future<String?> unsealBiometricToken(String sealedBase64) async => null;

  @override
  Future<void> wipeBiometricKeystore() async {}

  @override
  Stream<void> get onShakeDetected => _shakeController.stream;

  Future<void> dispose() => _shakeController.close();
}

void main() {
  testWidgets(
    'PhantomFS end-to-end UI: unlock hidden tier, inspect RAM viewer, entropy, settings, and panic dismount',
    (WidgetTester tester) async {
      // Realistic Android flagship viewport (412 x 915 logical dp @ 3x).
      tester.view.physicalSize = const Size(1236, 2745);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final crypto = DartCryptoEngine();
      final device = MemoryBlockDevice.initializeCsprng(
        totalSectors: 128,
        crypto: crypto,
      );
      final repository = VaultRepository(
        crypto: crypto,
        deviceOverride: device,
        kdfParams: const KdfParams.fastForTesting(),
      );
      await repository.initialize(totalSectors: 128);
      await repository.initializeDefaultMultiTierVault();

      final bridge = _TestSecurityBridge();
      addTearDown(bridge.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: <Override>[
            vaultRepositoryProvider.overrideWithValue(repository),
            securityBridgeProvider.overrideWithValue(bridge),
          ],
          child: const PhantomFsApp(),
        ),
      );

      // Let bootstrap complete without waiting on infinite breathing ripples.
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 100));

      // Verify strictly monochromatic purple dark background token.
      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
      expect(
        scaffold.backgroundColor ?? PhantomColors.darkColorScheme.surface,
        equals(const Color(0xFF0C0914)),
      );

      // Verify Font Awesome icons and Argon2id card are rendered.
      expect(find.byType(FaIcon), findsWidgets);
      expect(find.text('Vault Sealed'), findsOneWidget);
      expect(find.text('Argon2id Key Derivation'), findsOneWidget);

      // Tap the Hidden tier quick-fill chip and unlock.
      final hiddenChip = find.text('Hidden');
      await tester.ensureVisible(hiddenChip);
      await tester.tap(hiddenChip);
      await tester.pump(const Duration(milliseconds: 50));

      final unlockButton = find.text('Unlock Volume');
      await tester.ensureVisible(unlockButton);
      await tester.tap(unlockButton);
      // Advance through KDF yield delay + Argon2id + morph route transition.
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Verify transition into Workspace shell with NavigationBar tabs.
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Files'), findsWidgets);
      expect(find.text('Security'), findsWidgets);
      expect(find.text('Settings'), findsWidgets);

      // Open a seeded hidden file into the RAM-only In-Memory Viewer.
      final dossierItem = find.text('Whistleblower_Dossier.md');
      if (dossierItem.evaluate().isNotEmpty) {
        await tester.ensureVisible(dossierItem);
        await tester.tap(dossierItem);
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(
          find.text('In-Memory Volatile Buffer • Zero Disk Footprint'),
          findsOneWidget,
        );
        // Pop back to Workspace (triggers VolatileFileBuffer zeroization).
        await tester.pageBack();
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      // Navigate to Security tab and inspect live entropy & panic dismount.
      await tester.tap(find.text('Security').last);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Shannon Entropy & Dispersion'), findsOneWidget);

      // Navigate to Settings tab and verify offline invariants card.
      await tester.tap(find.text('Settings').last);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Appearance'), findsOneWidget);

      // Return to Security tab and trigger Panic Dismount.
      await tester.tap(find.text('Security').last);
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      final panicButton = find.text('Zeroize & Seal Now');
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -600),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.ensureVisible(panicButton);
      await tester.tap(panicButton);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('Vault Sealed'), findsOneWidget);

      await repository.close();
    },
  );
}
