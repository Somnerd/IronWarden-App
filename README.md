# IronWarden-App

**1-Toggle On-Device AI Privacy Shield** for **Windows, macOS, Linux, Android, and Browsers** (Chrome, Edge, Firefox).

IronWarden-App is the **Public MIT** client layer of the 3-repository IronWarden v1.4 architecture:

| Repository | Visibility / License | Role |
|---|---|---|
| [`Somnerd/IronWarden`](https://github.com/Somnerd/IronWarden) | Public · MIT | Core Rust PII firewall, selective MITM proxy, AES-256-GCM + HMAC-SHA256 audit vault, `iw_ffi` C-ABI |
| **`Somnerd/IronWarden-App`** | Public · MIT | Desktop, Android & Browser clients consuming pinned Core via `.core-version` |
| `Somnerd/IronWarden-Enterprise` | Private · Commercial | Paid Managed Fleet Control Plane (policy locking, shadow-AI governance, seat licensing, encrypted audit sink) |

---

## Community Edition vs. Paid Managed Enterprise

- **Community Edition (Free — 100% On-Device, Zero Server):**
  - 1-Toggle local shield with embedded `iw_ffi` Rust engine.
  - No account, no server, no telemetry.
  - 5 built-in presets (`Full Sovereign`, `Greek & EU`, `GDPR`, `HIPAA / Medical`, `PCI-DSS / Payment`).
  - Selective OS AI Proxy (PAC + per-device Local Root CA) for 40+ AI domains — banking and normal web traffic bypass directly.
  - Chrome / Edge / Firefox Pre-TLS Extension with live token rehydration.
  - Android 1-Tap Live AI Shield (Accessibility Auto-Scrub on Pause & Send), `Scrub PII` text-selection menu, and optional Shield Keyboard.
  - On-device Cryptographic Audit Vault verification + zero-PII JSON compliance report export.
  - Launch-at-login (`--minimized` to system tray) and automatic startup/shutdown stale-PAC self-healing.

- **Managed Enterprise Tier (Optional — Paid Control Plane):**
  - Open the **Enterprise** tab and connect to your organization's `IronWarden-Enterprise` server using an `iw_enroll_*` token (or deploy `~/.ironwarden/managed_bootstrap.json` via MDM).
  - Enforces org-locked compliance presets (`MANAGED BY <ORG> • POLICY v<N>` banner, locked chips in app & browser extension).
  - Hot-merges custom YAML detection rules and custom/blocked Shadow-AI domains with zero proxy restart.
  - Streams zero-knowledge encrypted `AuditPayload` records (never raw PII) to the organization's audit sink using the device's hardware-keystore token.
  - Background 60-second heartbeat detects policy updates and instant device revocation.

---

## Core Pinning (`.core-version`)

This repository does **not** vendor a duplicate copy of the Rust Core workspace or wrap `iw_ffi` in a secondary `cdylib`. Instead, `.core-version` pins the exact Core repository and commit SHA:

```env
CORE_REPO=https://github.com/Somnerd/IronWarden.git
CORE_REF=<pinned-commit-sha>
```

Build scripts automatically resolve `CORE_ROOT` via:
- `scripts/ensure_core.sh` (Linux / macOS)
- `scripts/ensure_core.ps1` (Windows)

To develop against a local IronWarden Core checkout without fetching from GitHub, set `IRONWARDEN_CORE_DIR=/path/to/IronWarden`.

---

## Building from Source

### Prerequisites
- Flutter SDK (stable, Dart ^3.13.2)
- Rust toolchain (`rustup`, `cargo`)
- Platform desktop build dependencies (MSVC on Windows; GTK3 + libsecret + libayatana-appindicator3 on Linux; Xcode CLT on macOS)

### Linux x64
```bash
chmod +x scripts/ensure_core.sh flutter/scripts/build_linux_x64.sh
./flutter/scripts/build_linux_x64.sh
```

### macOS Universal (`x86_64` + `arm64`)
```bash
chmod +x scripts/ensure_core.sh flutter/scripts/build_macos_universal.sh
./flutter/scripts/build_macos_universal.sh
```

### Windows x64
```powershell
.\flutter\scripts\build_native.ps1 -Target windows
cd flutter
flutter build windows --release
```

### Android ARM64
```powershell
# Builds libironwarden_ffi.so via Android NDK 28.2.13676358 and places it in jniLibs/arm64-v8a/
.\flutter\scripts\build_native.ps1 -Target android
cd flutter
flutter build apk --release --target-platform android-arm64
```
Note: `flutter/android/key.properties` and `*.jks` are strictly gitignored and must never be committed.

### Browser Extension (Chrome / Edge / Firefox)
Load `browser-extension/` as an unpacked extension in `chrome://extensions`, `edge://extensions`, or `about:debugging`, then copy the pairing token from the desktop app's **Shield** tab.

---

## Tests & Static Analysis

```bash
cd flutter
flutter pub get
flutter analyze
flutter test
```

## License

MIT — see [`LICENSE`](LICENSE).
