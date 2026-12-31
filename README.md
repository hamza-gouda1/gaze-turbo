<!-- SPDX-FileCopyrightText: 2026 Gundu Labs -->
<!-- SPDX-FileCopyrightText: 2026 Hamza Gouda -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later -->

# Gaze Turbo — Low-Latency Fork of Gaze

[![CI](https://github.com/hamza-gouda1/gaze-turbo/actions/workflows/ci.yml/badge.svg)](https://github.com/hamza-gouda1/gaze-turbo/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/hamza-gouda1/gaze-turbo?include_prereleases&label=release)](https://github.com/hamza-gouda1/gaze-turbo/releases)
[![Upstream Base](https://img.shields.io/badge/upstream-GunduLabs%2Fgaze%20v0.7.0-blue.svg)](https://github.com/GunduLabs/gaze/releases/tag/v0.7.0)
[![Merged Upstream](https://img.shields.io/badge/merged%20upstream-7%20PRs%20(%231099--%231102%2C%20%231119%2C%20%231317--%231318)-brightgreen.svg)](https://github.com/GunduLabs/gaze)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

**Gaze Turbo** is a performance-engineered fork and drop-in `gazed` overlay for **[GunduLabs/gaze](https://github.com/GunduLabs/gaze)** (`v0.7.0`), built for sub-second Linux IR facial authentication and a lean daemon footprint. Seven PRs from this fork (`#1099`–`#1102`, `#1119`, `#1317`, `#1318`) are already merged upstream; this branch layers only the remaining active-IR strobe liveness, framing, zero-allocation dark-frame skipping, parallel preflight, and systemd drop-in overlay tooling cleanly on top of `v0.7.0`.

> [!TIP]
> **Which one should you run?**
> - **Run stock [GunduLabs/gaze](https://github.com/GunduLabs/gaze)** (`v0.7.0`) if you want full distro packaging (`apt`/`dnf`/`AUR`/`Flatpak`/`Nix`, `systemd`/`dinit`) and strict upstream 2-pair eye-motion liveness. Seven PRs from this fork (`#1099`–`#1102`, `#1119`, `#1317`, `#1318`) are already merged into upstream (`#1317` and `#1318` on `main` post-`v0.7.0`)!
> - **Overlay `gaze-turbo`** if you use an active-strobe Windows Hello IR camera on systemd and want faster unlock (active-IR strobe liveness, opt-in `--single-frame-strobe`, tighter `1.5%` verification edge margin, boot-persistent `uvcvideo` USB autosuspend wake, and `MALLOC_ARENA_MAX=2` memory bounds) with one-command rollback to `/usr/bin/gazed`.

> [!WARNING]
> **Liveness trade-off**: Without `[liveness] ir_model = true`, upstream requires 2 eye-landmark pairs with motion ratio `>= 0.02`. Once physical IR strobe modulation is confirmed (`luma_delta >= 15`), `gaze-turbo`'s default mode lowers this to **1 pair** and ratio **`0.012`** (and counts full-window drift across 3+ frames). Dim strobe frames whose delta stays below `15` (from upstream `#1142`) retain upstream's strict 2-pair / `0.02` check. Opt-in `--single-frame-strobe` skips eye motion after confirmed strobe (`>= 15` delta) + match `>= 0.70`, fails closed unless `ir_model = false` and `[security] level` is `"low"`, `"medium"`, or `"custom"`, and clears pending matches across upstream `v0.7.0`'s duress open-eye confirmation gate (`#1276`). See [Security & Compatibility](#security--compatibility).

---

## `v0.7.0` Port Verification (Offline Checks)

Verified on **2026-12-25** on branch `rebase/upstream-v0.7.0` (based on `GunduLabs/gaze v0.7.0`, commit `4e03029`):

| Check | Result |
| --- | --- |
| `cargo fmt --all -- --check` | Pass |
| `cargo clippy --workspace --all-targets -- -D warnings` (incl. `gaze-gui`) | Pass (0 warnings) |
| `cargo test --workspace --release` | **1,118 passed, 0 failed, 3 ignored** (`gaze-cli` 174, `gaze-core` 186, `gaze-gui` 31, `gaze-security` 23, `gaze-vision` 199/1 ignored, `gazed` 402/2 ignored, `pam-gaze` 103) |
| Shell harnesses (`test-install.sh`, `test-keyring-pam.sh`, `test-kwallet-pam.sh`) | Pass (incl. 96 KDE PAM cases) |
| `scripts/check-pam-link.sh target/release/libpam_gaze.so` | Pass (no ORT/vision/GUI linkage) |
| `shellcheck -S warning` & `sync-translations.py --check` | Pass |
| `cargo audit` (445 crates) | Pass (0 advisories) |
| Stripped `gazed` binary vs stock `/usr/bin/gazed` (`v0.7.0`) | `15,368,872` B vs `15,357,840` B (+11,032 B, +0.07%) |

### Key `v0.7.0` Upstream Changes Affecting `gaze-turbo`

- **Wake IR pre-warm is now opt-in (`#1162`)**: Upstream `v0.6.2`/`v0.7.0` keeps PR `#1119`'s 4.0 s `WARM_IR_TTL` pre-warm machinery, but defaults `[auth] prewarm_ir_on_resume = false` (file-only key in `/etc/gaze/config.toml`, ignored while `resume_grace_ms > 0`). Set `prewarm_ir_on_resume = true` in `/etc/gaze/config.toml` if you want pre-warmed resume unlocks.
- **Direct V4L2 `NV12` IR capture (`#1255`)**: Upstream extends direct V4L2 `mmap` IR capture from `GREY` to `NV12`; `IrDarkFrameGate::sample_min_lit_luma()` preserves zero-alloc dark-frame skipping on both formats.
- **Duress open-eye confirmation (`#1276`)**: When `duress.enabled = true`, upstream requires 3 consecutive open-eye matched frames before unlocking. `gaze-turbo` clears any `pending_single_frame_match` on that gate so a single matched frame can never bypass it.
- **RPM ORT path & systemd-only overlay**: `scripts/install-local.sh` now checks `/usr/lib/gaze/libonnxruntime.so`, `/usr/lib64/gaze/libonnxruntime.so`, and `$GAZE_CPU_ORT_PATH`, falls back to `OPENCV_PKGCONFIG_NAME=opencv5` when building from source on OpenCV 5 hosts, and reports cleanly if `systemctl` is unavailable (upstream `v0.7.0` also added `dinit`).

---

## Measured Benchmarks

### Live 3-Way On-Hardware A/B (`v0.7.0`, FX608JHR, 2027-01-01)

Measured **2027-01-01** on **ASUS TUF Gaming F16 FX608JHR** (`i7-14650HX`, Linux `7.0.13-3-liquorix-amd64`, `640×360 GREY @ 15.0 fps` IR camera `3277:0096`, `liveness.enabled = true`, `ir_model = false`, `security.level = "medium"`, `encrypt_templates = true`, `unlock_gnome_keyring = true`, `duress.enabled = false`, `USB power/control = on` across all 3 runs). Each configuration was freshly restarted (`rollback-stock.sh` / `install-local.sh`), warmed with 1 `gaze test --verbose`, then measured with `./scripts/benchmark-gaze.sh --runs 10 --pam-runs 5 --delay 1.5 --usb-id 3277:0096` (stock `/usr/bin/gazed` `sha256:2a42c1dbf76d` vs overlay `/usr/local/bin/gazed` `sha256:4e5c396b6ea6` with `MALLOC_ARENA_MAX=2`):

| Metric | Stock `GunduLabs/gaze v0.7.0` | Gaze Turbo `v0.7.0` (Default 2-Frame Strobe) | Gaze Turbo `v0.7.0` (`--single-frame-strobe`) |
| --- | --- | --- | --- |
| **Warm CLI (`gaze test --verbose`, `N=10`)** | 9/10 pass · `p50` **537 ms** (`533–3651 ms`, `p95` 3651 ms, mean 941.3 ms; 1 liveness timeout) | 10/10 pass · `p50` **468.0 ms** (`401–806 ms`, `p95` 806 ms, mean 495.6 ms) | 10/10 pass · `p50` **323.0 ms** (`321–327 ms`, `p95` 327 ms, mean 323.5 ms) |
| **Real PAM (`sudo -k && sudo true`, `N=5`)** | 5/5 pass · `p50` **806.7 ms** (`539.3–2166.4 ms`, `p95` 2166.4 ms, mean 999.7 ms) | 5/5 pass · `p50` **406.3 ms** (`404.0–1350.2 ms`, `p95` 1350.2 ms, mean 595.0 ms) | 5/5 pass · `p50` **327.1 ms** (`323.7–335.1 ms`, `p95` 335.1 ms, mean 328.0 ms) |
| **Daemon Virtual Memory (`VSZ`)** | `1037.6 MiB` | **`269.7 MiB`** *(-74%)* | **`285.7 MiB`** *(-72.5%)* |
| **Cgroup Memory (`current` / `peak`)** | `84.8 MB` / `94.8 MB` | `84.9 MB` / **`87.1 MB`** *(-8% peak)* | **`66.5 MB` / `68.0 MB`** *(-28% peak)* |
| **RSS / Threads (`NLWP`) / Swap** | `103.9 MiB` / `10` / `0 B` | `102.1 MiB` / `10` / `0 B` | `100.9 MiB` / `10` / `0 B` |
| **Liveness Diagnostic Sample** | Upstream 2-pair `0.02` | `mode=strobe-1pair, strobe_delta=44, sim=0.7349` | `mode=single-frame-strobe, strobe_delta=47, sim=0.8080` |

```text
Median Real PAM Unlock Latency (v0.7.0, sudo N=5, 3277:0096 @ 15.0 fps = 66.7 ms/frame)
Stock v0.5.3 (historical baseline) |████████████████████████████████████████| ~830 ms (65 threads, 4.56 GiB VSZ)
Stock v0.7.0 (2-pair 0.02 liveness)|███████████████████████████████████████░| 806.7 ms (fast-case floor 539.3 ms; mean 999.7 ms)
Gaze Turbo (default 2-frame strobe)|████████████████████░░░░░░░░░░░░░░░░░░░░| 406.3 ms (-50% vs p50, -25% vs floor)
Gaze Turbo (--single-frame-strobe) |████████████████░░░░░░░░░░░░░░░░░░░░░░░░| 327.1 ms (-59% vs p50, -39% vs floor; 323.7–335.1 ms)
```

> [!NOTE]
> Stock `v0.7.0`'s fast-case floor (`533–539 ms`) matches `v0.6.1`, but holding still under upstream's strict 2-pair `>= 0.02` eye-motion requirement caused 1 CLI liveness timeout (9/10 pass) and multi-second tail spikes (`3651 ms` CLI, `2166.4 ms` PAM). Daemon-side `Claimed→Released` durations from `journalctl -u gazed` across all 15 `sudo` runs confirm the same ordering (`p50` `784.0 ms` stock vs `382.9 ms` 2-frame vs `302.6 ms` 1-frame; ~23–25 ms below `sudo` wall time).

<details>
<summary>Historical <code>v0.6.1</code> 3-way reference (FX608JHR, 2026-12-07, <code>N=3</code> PAM)</summary>

Measured **2026-12-07** on **ASUS TUF Gaming F16 FX608JHR** (`GunduLabs/gaze v0.6.1`, `e075276`, `USB power/control = on` across all 3 runs):

| Metric | Stock `GunduLabs/gaze v0.6.1` | Gaze Turbo (Default 2-Frame Strobe) | Gaze Turbo (`--single-frame-strobe`) |
| --- | --- | --- | --- |
| **Warm CLI (`gaze test --verbose`, `N=10`)** | 10/10 pass · `p50` **539.0 ms** (`534–1079 ms`, `p95` 1079 ms, mean 621.3 ms) | 10/10 pass · `p50` **408.5 ms** (`399–673 ms`, `p95` 673 ms, mean 482.9 ms) | 10/10 pass · `p50` **323.0 ms** (`321–1616 ms`, `321–323 ms` on 9/10 runs, mean 451.7 ms) |
| **Real PAM (`sudo -k && sudo true`, `N=3`)** | 3/3 pass · `p50` **537.3 ms** (`531.8–538.2 ms`) | 3/3 pass · `p50` **415.5 ms** (`396.8–422.1 ms`) | 3/3 pass · `p50` **325.0 ms** (`323.3–536.8 ms`; `323.3–325.0 ms` warm) |
| **Daemon Virtual Memory (`VSZ`)** | `839.4 MiB` | **`263.3 MiB`** *(-69%)* | **`279.4 MiB`** *(-67%)* |
| **Cgroup Memory (`current` / `peak`)** | `103.8 MB` / `107.8 MB` | **`70.8 MB` / `73.7 MB`** *(-32% peak)* | **`85.7 MB` / `87.1 MB`** *(-19% peak)* |
| **RSS / Threads (`NLWP`) / Swap** | `102.6 MiB` / `9` / `0 B` | `102.1 MiB` / `9` / `0 B` | `100.7 MiB` / `9` / `0 B` |
| **Liveness Diagnostic Sample** | Upstream 2-pair `0.02` | `mode=strobe-1pair, strobe_delta=133` | `mode=single-frame-strobe, strobe_delta=127` |

</details>

---

## Upstream Track Record & Fork-Only Delta

### Merged Upstream into `GunduLabs/gaze` (7 PRs)

| PR | Optimization | Shipped In |
| --- | --- | --- |
| [#1099](https://github.com/GunduLabs/gaze/pull/1099) | Lazy-load unused RGB/MiniFASNet sessions & shared 4-thread ORT pool | `v0.6.0` |
| [#1100](https://github.com/GunduLabs/gaze/pull/1100) | Skip `BGR2RGB` on monochrome IR & reuse detector/recognizer scratch tensors | `v0.6.0` |
| [#1101](https://github.com/GunduLabs/gaze/pull/1101) | Zero-probe `/dev/v4l/by-path` PipeWire resolution & parallel D-Bus checks | `v0.6.0` |
| [#1102](https://github.com/GunduLabs/gaze/pull/1102) | Direct Linux V4L2 `mmap` `GREY` backend & zero-alloc raw-luma dark gate | `v0.6.0` |
| [#1119](https://github.com/GunduLabs/gaze/pull/1119) | Event-driven `PrepareForSleep(false)` IR camera wake pre-warm (`prewarm_ir_on_resume` opt-in in `v0.6.2+` / `#1162`) | `v0.6.1` |
| [#1317](https://github.com/GunduLabs/gaze/pull/1317) | Satisfy `clippy::unnecessary_lazy_evaluations` on Rust `1.101.0` | `main` (post-`v0.7.0`) |
| [#1318](https://github.com/GunduLabs/gaze/pull/1318) | Preserve zero-alloc dark-frame skipping on steady-dim IR streams | `main` (post-`v0.7.0`) |

### Remaining Fork-Only Changes Over `v0.7.0`

[View full diff over `GunduLabs/gaze v0.7.0` →](https://github.com/GunduLabs/gaze/compare/v0.7.0...hamza-gouda1:gaze-turbo:main)

1. **Active-IR Strobe Liveness (`crates/gazed/src/liveness.rs`, `verify.rs`)**: `IrStrobeTracker` confirms physical emitter modulation (`StrobeDark` vs `Lit` delta `>= 15`), reducing eye-motion liveness to 1 pair (`STROBE_EYE_MOTION_RATIO = 0.012`), plus full-window cumulative drift across 3+ frames and structured `IR liveness:` diagnostics in `gaze test --verbose`.
2. **Opt-In Single-Frame Strobe Mode (`crates/gazed/src/liveness.rs`, `verify.rs`)**: Enabled via `GAZE_TURBO_SINGLE_FRAME_STROBE=1` (`--single-frame-strobe`), unlocks immediately on confirmed strobe + match `>= 0.70` (including `Lit → StrobeDark` frame order), clears stale pending matches on `EmitterDark`/rotation/non-usable/missing-embedding/non-match/weak-`Lit`-match/duress/attention/`duress.open_confirmed()` paths, and uses a fail-closed allowlist (`"low"`, `"medium"`, `"custom"` with `ir_model = false`).
3. **Post-`#1142` Zero-Alloc Preservation (`crates/gaze-vision/src/face.rs`, `verify.rs`)**: `IrDarkFrameGate::sample_min_lit_luma()` keeps steady dim non-strobing frames at `threshold` so zero-alloc raw-`GREY`/`NV12` dark-frame skipping stays intact alongside `#1142` dim strobe-lit support. *(Now merged upstream on `main` post-`v0.7.0` via `#1318`; still carried on this branch over the `v0.7.0` tag.)*
4. **Verification Framing & Parallel Preflight (`crates/gaze-vision/src/face.rs`, `verify.rs`)**: Uses a `1.5%` verification edge-clip margin (`VERIFY_EDGE_MARGIN`) while keeping enrollment strict at `5.0%`, and joins `is_lid_closed` + `seat_camera_available` concurrently via `tokio::join!` inside `acquire_camera_lease`.
5. **Drop-In Ops, USB Wake & Benchmark Harness (`scripts/install-local.sh`, `rollback-stock.sh`, `benchmark-gaze.sh`)**: Installs `/usr/local/bin/gazed` via systemd drop-in (`MALLOC_ARENA_MAX=2`, `MemoryHigh=350M`, `MemoryMax=600M`), adds boot-persistent `uvcvideo` `power/control=on` udev rules, checks `/usr/lib/gaze` and `/usr/lib64/gaze` for ORT, verifies daemon health post-restart, provides clean 1-command rollback, and bundles a reproducible benchmark script.

---

## Security & Compatibility

- **Drop-in compatibility**: Uses upstream's `com.gundulabs.Gaze` D-Bus protocol, `/etc/gaze/config.toml`, TPM-sealed AES-256-GCM templates, `unlock_gnome_keyring` / `unlock_kwallet`, and `check_trusted_node` physical V4L2 verification without re-enrollment.
- **Threat-model boundaries**: `IrStrobeTracker` only inspects luma modulation (`>= 15`) and eye motion; `--single-frame-strobe` trades eye-motion anti-spoofing for lower latency and assumes a physical active-IR camera threat model. For stricter threat models, use default 2-frame mode, set `[liveness] ir_model = true` or `[security] level = "high"`/`"maximum"`, and enable full-disk encryption (LUKS) for `/var/lib/gaze`.

---

## Install, Benchmark & Rollback

Install **[upstream `GunduLabs/gaze`](https://gaze.gundulabs.com/guide/installation)** (`v0.7.0+`) first so CLI, GUI, PAM, D-Bus, and `libonnxruntime.so` are in place, then overlay `gaze-turbo`:

```bash
# Option A: Prebuilt release tarball (verify SHA256SUMS from GitHub Releases)
tar -xzf gaze-turbo-v0.7.0-turbo.1-linux-x86_64.tar.gz
cd gaze-turbo-v0.7.0-turbo.1-linux-x86_64
sudo ./scripts/install-local.sh --usb-wake 3277:0096          # default 2-frame strobe
# sudo ./scripts/install-local.sh --single-frame-strobe --usb-wake 3277:0096

# Option B: Build from source
cargo build --release --locked -p gazed
./scripts/install-local.sh --skip-build --usb-wake 3277:0096

# Optional (v0.6.2+): re-enable wake IR pre-warm in /etc/gaze/config.toml
# [auth]
# prewarm_ir_on_resume = true

# Verify & reproduce benchmarks locally
gaze doctor --verbose
./scripts/benchmark-gaze.sh --label my-ir-cam --runs 10 --usb-id 3277:0096

# Revert cleanly to stock /usr/bin/gazed (removes drop-in override and USB wake udev rule)
./scripts/rollback-stock.sh
```

> [!NOTE]
> When building the full workspace from source (`gaze-cli`, `gaze-gui`, `pam-gaze`), always build `gazed` separately from the client crates (or use `just build-rust`) so ONNX Runtime is never linked into `pam_gaze.so` (see [`Justfile`](Justfile)).

---

## Upstream Documentation & License

- **Upstream Documentation**: [gaze.gundulabs.com](https://gaze.gundulabs.com) · [Installation](https://gaze.gundulabs.com/guide/installation) · [Configuration](https://gaze.gundulabs.com/guide/configuration) · [PAM](https://gaze.gundulabs.com/guide/pam) · [Upstream README (`v0.7.0`)](https://github.com/GunduLabs/gaze/tree/v0.7.0#readme)
- **License**: Free software under [`GPL-3.0-or-later`](LICENSE). Copyright © 2026 Gundu Labs and contributors (fork additions © 2026 Hamza Gouda).
