# Contributing to PhantomFS

Thank you for your interest in contributing to PhantomFS.

## Architectural Rules

1. **`lib/core/` Must Remain 100% Pure Dart:** Never import `package:flutter` or `dart:io` inside `lib/core/`. All cryptographic primitives and storage abstractions are injected via pure-Dart interfaces.
2. **Offline-First Invariant:** Never add `android.permission.INTERNET`, telemetry SDKs, crash reporters, or runtime network font loaders.
3. **Monochromatic Purple Design System:** Follow `lib/app/theme/phantom_theme.dart` strictly. Do not introduce yellow, amber, orange, or rainbow hues.
4. **Zero-Leak Viewer Policy:** Never write decrypted plaintext to cache, temporary directories, or shared storage.

## Development Workflow

```bash
flutter pub get
dart format --output=none --set-exit-if-changed .
flutter analyze --fatal-infos --fatal-warnings
flutter test --coverage
```

## Commit Convention

Use [Conventional Commits](https://www.conventionalcommits.org/):
- `feat(core): ...`
- `feat(crypto): ...`
- `feat(ui): ...`
- `fix(android): ...`
- `test(fuzz): ...`
- `ci(release): ...`
