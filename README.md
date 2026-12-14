# PhantomFS

**Offline, plausibly deniable encrypted virtual filesystem and mobile vault for Android** — built with pure-Dart cryptographic storage primitives, libsodium (`sodium_libs`) XChaCha20-Poly1305 & Argon2id, 4-round balanced Feistel sector dispersion, and a strictly monochromatic purple Material 3 Expressive UI.

---

## Security & Cryptographic Architecture

| Guarantee | Mechanism |
| :--- | :--- |
| **Zero-Signature Container** | Containers are initialized 100% with CSPRNG bytes. Zero magic bytes, zero header signatures, zero salt offsets, and zero volume-count metadata on disk. |
| **Memory-Hard KDF** | **Argon2id** (`m = 65536 KiB`, `p = 4`, `t = 3`) with domain-separated tags (`phantomfs-v1-tier0`, `phantomfs-v1-tier1`, `phantomfs-v1-duress`) deriving $K_{\text{enc}}$, $K_{\text{perm}}$, and root superblock sector $B_{\text{root}}$. |
| **4-Round Feistel Dispersion** | Cycle-walking 4-round balanced Feistel permutation maps logical block $i$ to physical sector $P(i) = \text{Feistel}_4(K_{\text{perm}}, i) \pmod N$, scattering sequential writes uniformly across the container. |
| **Per-Sector AEAD** | Fixed **4096-byte** physical sectors: `[16 B Poly1305 Tag | 4080 B XChaCha20 Ciphertext]` with deterministic `BLAKE2b-192(K_enc || VolumeEpoch || LogicalBlockIndex || WriteGeneration)` nonces and sector-bound AAD. |
| **Multi-Tier Coercion Resistance** | Tier 0 (Outer Decoy), Tier 1 (Hidden Inner Volume), and Duress passphrase coexist inside the same container with cross-volume overwrite protection. |
| **Zero-Leak In-Memory Viewer** | Decrypted files live strictly in volatile `Uint8List` buffers overwritten with zeros (`secureZeroMemory`) on viewer exit, backgrounding, shake, or Panic Dismount — never written to `/tmp` or cache. |
| **Android OS Hardening** | **Zero `android.permission.INTERNET`** (enforced via `tools:node="remove"` and verified by `apkanalyzer`), `FLAG_SECURE` screen-capture blocking, `android:allowBackup="false"`, hardware-backed Keystore wrap, and accelerometer shake-to-lock. |

---

## Design System & Motion

- Grounded in **Google Material Design MCP** (`https://design.googleapis.com/mcp`) seeded with deep amethyst purple (`#7C4DFF` / `#5E35B1`).
- Strictly monochromatic purple / violet / lavender palette across dark (`#0C0914`, `#151022`, `#1F1830`, `#2A2140`, `#D0BCFF`, `#9A7BFF`, `#3E335C`) and light themes — **zero yellow, amber, orange, or rainbow hues**.
- Offline bundled **Space Grotesk** (display/headlines) and **Inter** (body) `.ttf` fonts with `FontFeature.tabularFigures()` for jitter-free counters.
- **FontAwesome (`font_awesome_flutter`)** iconography paired with Material 3 Emphasized easing (`Cubic(0.2, 0.0, 0.0, 1.0)`), spring physics, concentric biometric ripple rings, `SharedAxisTransition`, and morph transitions.

---

## Repository Layout

```text
phantomfs/
├── lib/
│   ├── main.dart
│   ├── app/          # Riverpod DI, go_router, M3 purple ThemeData, motion tokens
│   ├── core/         # 100% PURE DART: Feistel mapper, block device, CoW mini-FS, multi-tier manager, entropy analyzer
│   ├── crypto/       # libsodium (sodium_libs) adapter + pure-Dart RFC reference engine + zeroization
│   ├── data/         # RandomAccessFile container I/O, Android Keystore/Shake bridge, VaultRepository
│   ├── features/     # unlock, workspace, viewer (in-memory only), security, settings
│   └── l10n/         # Localization ARB files
├── android/app/src/main/
│   ├── AndroidManifest.xml        # HARD INVARIANT: ZERO android.permission.INTERNET
│   └── kotlin/dev/phantomfs/...   # MainActivity (FLAG_SECURE), KeystoreBridge, ShakeDetector
├── test/             # Pure-Dart unit (>=90% core), RFC KATs, bit-flip tamper, Shannon entropy, 10k+ fuzz tests
├── tool/             # Architectural & security invariant verifier
└── .github/workflows/
    ├── ci.yml
    └── build-release.yml
```

---

## Verification & Local Commands

```bash
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos --fatal-warnings
dart run tool/verify_invariants.dart
flutter test --coverage
dart run tool/verify_invariants.dart --check-coverage 90
```

## License

Released under the [MIT License](LICENSE). See [SECURITY.md](SECURITY.md) for threat model and vulnerability disclosure details.
