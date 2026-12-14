# Changelog

All notable changes to PhantomFS are documented in this file.

## [1.0.0] - 2026-12-14

### Added
- **Pure-Dart Plausibly Deniable Storage Engine (`lib/core/`):**
  - Zero-signature CSPRNG-initialized raw container format (`4096 B` physical sectors).
  - 4-round balanced cycle-walking Feistel sector permutation (`FeistelSectorMapper`).
  - Per-sector XChaCha20-Poly1305 AEAD (`16 B tag || 4080 B ciphertext`) with deterministic `BLAKE2b-192` nonces.
  - Copy-on-Write (CoW) mini-filesystem with directories, files, metadata, timestamps, and atomic superblock commits.
  - Multi-tier coercion resistance: Outer Decoy (Tier 0), Hidden Inner Volume (Tier 1) with cross-volume overwrite guard, and Duress passphrase support.
  - Real-time Shannon entropy and Chi-Square uniformity analyzer.
- **Cryptography Layer (`lib/crypto/`):**
  - `sodium_libs` native libsodium engine (`SodiumCryptoEngine`) for Android runtime.
  - Pure-Dart RFC 8439 / draft-irtf-cfrg-xchacha / RFC 7693 / Argon2id (`DartCryptoEngine`) for host verification, KATs, and deterministic cross-platform testing.
  - Secure volatile buffer zeroization (`secureZeroMemory`).
- **Android Hardening & Data Layer (`android/`, `lib/data/`):**
  - Strict zero-`INTERNET` `AndroidManifest.xml` with `android:allowBackup="false"`.
  - Kotlin `MainActivity` with `WindowManager.LayoutParams.FLAG_SECURE`, hardware-backed `KeystoreBridge`, and accelerometer `ShakeDetector`.
- **Material 3 Expressive Monochromatic Purple UI (`lib/app/`, `lib/features/`):**
  - Design tokens grounded in Google Material Design MCP (`#0C0914`..`#D0BCFF`).
  - Offline bundled **Space Grotesk** and **Inter** `.ttf` fonts + **FontAwesome** (`font_awesome_flutter`) iconography.
  - Animated `VaultUnlockScreen` (concentric biometric ripple rings + live Argon2id progress card), `WorkspaceScreen` (segmented storage bar, filter chips, staggered cards, `SharedAxisTransition`), `InMemoryViewerScreen` (zero-disk volatile viewer), `SecurityScreen` (Shannon entropy gauge, Feistel status, multi-tier toggles, haptic Panic Dismount), and `SettingsScreen`.
- **Verification & CI/CD:**
  - Comprehensive unit tests (`>=90%` `lib/core/` coverage), crypto KATs, single-bit tamper tests, Shannon entropy & Chi-Square tests, and 10,000+ malformed-sector fuzz tests.
  - GitHub Actions `ci.yml` and tag/manual `build-release.yml` with `apkanalyzer` zero-`INTERNET` verification.
