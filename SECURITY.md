# Security Policy

## Supported Versions

| Version | Supported |
| ------- | --------- |
| 1.0.x   | Yes       |

## Threat Model & Cryptographic Guarantees

PhantomFS is engineered to defend against offline forensic inspection, compelled passphrase disclosure (plausible deniability), and unencrypted temporary-file leakage:

- **Zero-Signature Containers:** Containers contain no magic bytes, salt offsets, or volume-count headers. Unallocated space and unmounted hidden volumes are cryptographically indistinguishable from CSPRNG noise ($\ge 7.99$ bits/byte Shannon entropy).
- **Key Derivation:** Argon2id (`m = 65536 KiB`, `p = 4`, `t = 3`) with domain separation (`phantomfs-v1-tier0`, `phantomfs-v1-tier1`, or custom tier tag).
- **Per-Sector Authenticated Encryption:** XChaCha20-Poly1305 over 4096-byte sectors (`16 B Poly1305 tag || 4080 B ciphertext`) with deterministic `BLAKE2b-192` nonces.
- **4-Round Balanced Feistel Dispersion:** Logical block indices are bijectively permuted across physical sectors via cycle-walking Feistel so sequential writes leave no contiguous clusters.
- **Offline & Zero-Leak Hardening:**
  - Zero `android.permission.INTERNET` permission in the merged Android manifest.
  - `FLAG_SECURE` enabled globally to prevent screenshots and task-switcher previews.
  - Decrypted file payloads exist strictly in volatile `Uint8List` buffers that are zero-filled on close, backgrounding, idle timeout, panic dismount, or device shake.

## Reporting a Vulnerability

Please report security vulnerabilities responsibly by opening a private Security Advisory on GitHub at `https://github.com/taezeem14/phantomfs/security/advisories/new`. Do not file public issues for unpatched cryptographic or memory-leak vulnerabilities.
