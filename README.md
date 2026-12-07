<!-- SPDX-FileCopyrightText: 2026 Gundu Labs -->
<!-- SPDX-FileCopyrightText: 2026 Hamza Gouda -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later -->

# Gaze Turbo — Low-Latency Fork of Gaze

[![CI](https://github.com/hamza-gouda1/gaze-turbo/actions/workflows/ci.yml/badge.svg)](https://github.com/hamza-gouda1/gaze-turbo/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/hamza-gouda1/gaze-turbo?include_prereleases&label=release)](https://github.com/hamza-gouda1/gaze-turbo/releases)
[![Upstream Base](https://img.shields.io/badge/upstream-GunduLabs%2Fgaze%20v0.6.1-blue.svg)](https://github.com/GunduLabs/gaze/releases/tag/v0.6.1)
[![Merged Upstream](https://img.shields.io/badge/merged%20upstream-5%20PRs%20(%231099--%231102%2C%20%231119)-brightgreen.svg)](https://github.com/GunduLabs/gaze)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

**Gaze Turbo** is a performance-engineered fork and drop-in `gazed` overlay for **[GunduLabs/gaze](https://github.com/GunduLabs/gaze)** (`v0.6.1`), built for sub-second Linux IR facial authentication and a lean daemon footprint. On a 15 fps active-strobe IR camera (`3277:0096`), median `sudo` PAM unlock drops from **537.3 ms** on stock `v0.6.1` to **415.5 ms** by default (`408.5 ms` CLI) and **325.0 ms** with opt-in `--single-frame-strobe` (`323.0 ms` CLI), while `MALLOC_ARENA_MAX=2` cuts daemon `VSZ` from **839.4 MiB** to **263.3–279.4 MiB** and cgroup peak memory from **107.8 MB** to **73.7–87.1 MB**.

> [!TIP]
> **Which one should you run?**
> - **Run stock [GunduLabs/gaze](https://github.com/GunduLabs/gaze)** (`v0.6.1`) if you want full distro packaging (`apt`/`dnf`/`AUR`/`Flatpak`/`Nix`) and strict upstream 2-pair eye-motion liveness. Five major performance optimizations from this fork (`#1099`–`#1102`, `#1119`) are already built into upstream!
> - **Overlay `gaze-turbo`** if you use an active-strobe Windows Hello IR camera and want faster unlock (active-IR strobe liveness, opt-in `--single-frame-strobe`, tighter `1.5%` verification edge margin, boot-persistent `uvcvideo` USB autosuspend wake, and `MALLOC_ARENA_MAX=2` memory bounds) with one-command rollback to `/usr/bin/gazed`.

> [!WARNING]
> **Liveness trade-off**: Without `[liveness] ir_model = true`, upstream requires 2 eye-landmark pairs with motion ratio `>= 0.02`. Once physical IR strobe modulation is confirmed (`luma_delta >= 15`), `gaze-turbo`'s default mode lowers this to **1 pair** and ratio **`0.012`** (and counts full-window drift across 3+ frames). Dim strobe frames whose delta stays below `15` (from upstream `#1142`) retain upstream's strict 2-pair / `0.02` check. Opt-in `--single-frame-strobe` skips eye motion after confirmed strobe (`>= 15` delta) + match `>= 0.70`, and is **automatically disabled** when `ir_model = true` or `[security] level` is `"high"` or `"maximum"`. See [Security & Compatibility](#security--compatibility).

---

## Verified Post-`v0.6.1` Benchmarks

Re-measured on **2026-12-07** after syncing with **`GunduLabs/gaze v0.6.1`** (`e075276`) on **ASUS TUF Gaming F16 FX608JHR** (`i7-14650HX`, `640×360 GREY @ 15.0 fps` IR camera `3277:0096`, `liveness.enabled = true`, `ir_model = false`, `security.level = "medium"`, `encrypt_templates = true`, `unlock_gnome_keyring = true`, `USB power/control = on` across all 3 runs so daemon/liveness differences are isolated cleanly) via [`scripts/benchmark-gaze.sh`](scripts/benchmark-gaze.sh):

| Metric | Stock `GunduLabs/gaze v0.6.1` | Gaze Turbo (Default 2-Frame Strobe) | Gaze Turbo (`--single-frame-strobe`) |
| --- | --- | --- | --- |
| **Warm CLI (`gaze test --verbose`, `N=10`)** | 10/10 pass · `p50` **539.0 ms** (`534–1079 ms`, `p95` 1079 ms, mean 621.3 ms) | 10/10 pass · `p50` **408.5 ms** (`399–673 ms`, `p95` 673 ms, mean 482.9 ms) | 10/10 pass · `p50` **323.0 ms** (`321–1616 ms`, `321–323 ms` on 9/10 runs, mean 451.7 ms) |
| **Real PAM (`sudo -k && sudo true`, `N=3`)** | 3/3 pass · `p50` **537.3 ms** (`531.8–538.2 ms`) | 3/3 pass · `p50` **415.5 ms** (`396.8–422.1 ms`) | 3/3 pass · `p50` **325.0 ms** (`323.3–536.8 ms`; `323.3–325.0 ms` warm) |
| **Daemon Virtual Memory (`VSZ`)** | `839.4 MiB` | **`263.3 MiB`** *(-69%)* | **`279.4 MiB`** *(-67%)* |
| **Cgroup Memory (`current` / `peak`)** | `103.8 MB` / `107.8 MB` | **`70.8 MB` / `73.7 MB`** *(-32% peak)* | **`85.7 MB` / `87.1 MB`** *(-19% peak)* |
| **RSS / Threads (`NLWP`) / Swap** | `102.6 MiB` / `9` / `0 B` | `102.1 MiB` / `9` / `0 B` | `100.7 MiB` / `9` / `0 B` |
| **Liveness Diagnostic Sample** | Upstream 2-pair `0.02` | `mode=strobe-1pair, strobe_delta=133` | `mode=single-frame-strobe, strobe_delta=127` |

```text
Median Real PAM Unlock Latency (sudo, 3277:0096 @ 15.0 fps = 66.7 ms/frame)
Stock v0.5.3 (historical baseline) |████████████████████████████████████████| ~830 ms (65 threads, 4.56 GiB VSZ)
Stock v0.6.1 (with 5 merged PRs)   |██████████████████████████░░░░░░░░░░░░░░| 537.3 ms
Gaze Turbo (default 2-frame strobe)|████████████████████░░░░░░░░░░░░░░░░░░░░| 415.5 ms (-23% vs v0.6.1)
Gaze Turbo (--single-frame-strobe) |████████████████░░░░░░░░░░░░░░░░░░░░░░░░| 325.0 ms (-40% vs v0.6.1; ~296 ms is UVC boot + 1-frame strobe floor)
```

> [!NOTE]
> Historically (pre-`v0.6.0`), stock `gazed v0.5.3` took **777–896 ms** (with spikes >2 s), spawned **65 threads**, and mapped **4.56 GiB VSZ** with **149 MB swap**. Upstreaming `#1099`–`#1102` and `#1119` brought those core gains directly into `GunduLabs/gaze v0.6.0`/`v0.6.1`. In addition, on laptops where `uvcvideo` leaves USB autosuspend enabled (`power/control=auto`), `--usb-wake VID:PID` prevents cold-idle USB resume stalls.

---

## Upstream Track Record & Fork-Only Delta

### Merged Upstream into `GunduLabs/gaze` (5 PRs)

| PR | Optimization | Shipped In |
| --- | --- | --- |
| [#1099](https://github.com/GunduLabs/gaze/pull/1099) | Lazy-load unused RGB/MiniFASNet sessions & shared 4-thread ORT pool | `v0.6.0` |
| [#1100](https://github.com/GunduLabs/gaze/pull/1100) | Skip `BGR2RGB` on monochrome IR & reuse detector/recognizer scratch tensors | `v0.6.0` |
| [#1101](https://github.com/GunduLabs/gaze/pull/1101) | Zero-probe `/dev/v4l/by-path` PipeWire resolution & parallel D-Bus checks | `v0.6.0` |
| [#1102](https://github.com/GunduLabs/gaze/pull/1102) | Direct Linux V4L2 `mmap` `GREY` backend & zero-alloc raw-luma dark gate | `v0.6.0` |
| [#1119](https://github.com/GunduLabs/gaze/pull/1119) | Event-driven `PrepareForSleep(false)` IR camera wake pre-warm + maintainer hardening | `v0.6.1` (`main`) |

### Remaining Fork-Only Changes Over `v0.6.1`

[View full diff over `GunduLabs/gaze v0.6.1` →](https://github.com/GunduLabs/gaze/compare/v0.6.1...hamza-gouda1:gaze-turbo:main)

1. **Active-IR Strobe Liveness (`crates/gazed/src/liveness.rs`, `verify.rs`)**: `IrStrobeTracker` confirms physical emitter modulation (`StrobeDark` vs `Lit` delta `>= 15`), reducing eye-motion liveness to 1 pair (`STROBE_EYE_MOTION_RATIO = 0.012`), plus full-window cumulative drift across 3+ frames and structured `IR liveness:` diagnostics in `gaze test --verbose`.
2. **Opt-In Single-Frame Strobe Mode (`crates/gazed/src/liveness.rs`, `verify.rs`)**: Enabled via `GAZE_TURBO_SINGLE_FRAME_STROBE=1` (`--single-frame-strobe`), unlocks immediately on confirmed strobe + match `>= 0.70` (including `Lit → StrobeDark` frame order), clears stale pending matches on `EmitterDark`/duress/attention paths, and hard-disables under `ir_model = true` or `security.level` `"high"`/`"maximum"`.
3. **Post-`#1142` Zero-Alloc Preservation (`crates/gaze-vision/src/face.rs`, `verify.rs`)**: `IrDarkFrameGate::sample_min_lit_luma()` keeps steady dim non-strobing frames at `threshold` so zero-alloc raw-`GREY` dark-frame skipping stays intact alongside `#1142` dim strobe-lit support.
4. **Verification Framing & Parallel Preflight (`crates/gaze-vision/src/face.rs`, `verify.rs`)**: Uses a `1.5%` verification edge-clip margin (`VERIFY_EDGE_MARGIN`) while keeping enrollment strict at `5.0%`, and joins `is_lid_closed` + `seat_camera_available` concurrently via `tokio::join!`.
5. **Drop-In Ops, USB Wake & Benchmark Harness (`scripts/install-local.sh`, `rollback-stock.sh`, `benchmark-gaze.sh`)**: Installs `/usr/local/bin/gazed` via systemd drop-in (`MALLOC_ARENA_MAX=2`, `MemoryHigh=350M`, `MemoryMax=600M`), adds boot-persistent `uvcvideo` `power/control=on` udev rules, verifies daemon health post-restart, provides clean 1-command rollback, and bundles a reproducible benchmark script.

---

## Security & Compatibility

- **Drop-in compatibility**: Uses upstream's `com.gundulabs.Gaze` D-Bus protocol, `/etc/gaze/config.toml`, TPM-sealed AES-256-GCM templates, `unlock_gnome_keyring` / `unlock_kwallet`, and `check_trusted_node` physical V4L2 verification without re-enrollment.
- **Threat-model boundaries**: `IrStrobeTracker` only inspects luma modulation (`>= 15`) and eye motion; `--single-frame-strobe` trades eye-motion anti-spoofing for ~90 ms lower latency and assumes a physical active-IR camera threat model. For stricter threat models, use default 2-frame mode, set `[liveness] ir_model = true` or `[security] level = "high"`/`"maximum"`, and enable full-disk encryption (LUKS) for `/var/lib/gaze`.

---

## Install, Benchmark & Rollback

Install **[upstream `GunduLabs/gaze`](https://gaze.gundulabs.com/guide/installation)** (`v0.6.1+`) first so CLI, GUI, PAM, D-Bus, and `/usr/lib/gaze/libonnxruntime.so` are in place, then overlay `gaze-turbo`:

```bash
# Option A: Prebuilt release tarball (verify SHA256SUMS from GitHub Releases)
tar -xzf gaze-turbo-v0.6.1-turbo.1-linux-x86_64.tar.gz
cd gaze-turbo-v0.6.1-turbo.1-linux-x86_64
sudo ./scripts/install-local.sh --usb-wake 3277:0096          # default 2-frame strobe
# sudo ./scripts/install-local.sh --single-frame-strobe --usb-wake 3277:0096

# Option B: Build from source
cargo build --release --locked -p gazed
./scripts/install-local.sh --skip-build --usb-wake 3277:0096

# Verify & reproduce benchmarks locally
gaze doctor --verbose
./scripts/benchmark-gaze.sh --label my-ir-cam --runs 10 --usb-id 3277:0096

# Revert cleanly to stock /usr/bin/gazed (removes drop-in override and USB wake udev rule)
./scripts/rollback-stock.sh
```

> [!NOTE]
> When building the full workspace from source (`gaze-cli`, `gaze-gui`, `pam-gaze`), always use `just build-rust` rather than `cargo build --workspace` so ONNX Runtime is never linked into `pam_gaze.so` (see [`AGENTS.md`](AGENTS.md)).

---

## Upstream Documentation & License

- **Upstream Documentation**: [gaze.gundulabs.com](https://gaze.gundulabs.com) · [Installation](https://gaze.gundulabs.com/guide/installation) · [Configuration](https://gaze.gundulabs.com/guide/configuration) · [PAM](https://gaze.gundulabs.com/guide/pam) · [Upstream README (`v0.6.1`)](https://github.com/GunduLabs/gaze/tree/v0.6.1#readme)
- **License**: Free software under [`GPL-3.0-or-later`](LICENSE). Copyright © 2026 Gundu Labs and contributors (fork additions © 2026 Hamza Gouda).
