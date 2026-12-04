<!-- SPDX-FileCopyrightText: 2026 Gundu Labs -->
<!-- SPDX-FileCopyrightText: 2026 Hamza Gouda -->
<!-- SPDX-License-Identifier: GPL-3.0-or-later -->

# Gaze Turbo — Low-Latency Fork of Gaze

[![CI](https://github.com/hamza-gouda1/gaze-turbo/actions/workflows/ci.yml/badge.svg)](https://github.com/hamza-gouda1/gaze-turbo/actions/workflows/ci.yml)
[![Docs](https://github.com/hamza-gouda1/gaze-turbo/actions/workflows/docs.yml/badge.svg)](https://github.com/hamza-gouda1/gaze-turbo/actions/workflows/docs.yml)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)
[![Synced with GunduLabs/gaze main](https://img.shields.io/badge/Synced%20with-GunduLabs%2Fgaze%20main-555555.svg)](https://github.com/GunduLabs/gaze)

**Gaze Turbo** is a performance-engineered fork of **[Gaze](https://github.com/GunduLabs/gaze)** built for low-latency Linux IR facial authentication and a minimal daemon memory footprint. On the test laptop below, PAM unlock takes **~435 ms** by default. With the opt-in `--single-frame-strobe` mode, it takes **~310 ms**, or **~166 ms** after suspend. The fork keeps upstream's trusted-camera checks, TPM-sealed template storage, keyring unlock support, and PAM/D-Bus wire compatibility.

> [!WARNING]
> **Liveness trade-off**: This fork's liveness checks are less strict than upstream's. Without the IR anti-spoof model (`[liveness] ir_model`), upstream requires at least 2 eye-landmark frame pairs, with the strongest pair-to-pair motion ratio reaching `0.02`. Once the IR strobe is confirmed, this fork's default mode requires only 1 pair and a ratio of `0.012`. With 3 or more frames, the fork also counts total movement between the first and last frames, whether or not the strobe is confirmed. `--single-frame-strobe` can skip the eye-motion check entirely and rely on the IR strobe plus a face match of at least `0.70`. See [Security & Compatibility](#security--compatibility).

> [!IMPORTANT]
> **Upstream Origin & License**: Forked directly from **[GunduLabs/gaze](https://github.com/GunduLabs/gaze)** at release tag **`v0.5.3`** (commit `fe11635`) by **Gundu Labs**, preserving full Git history under the **[GNU General Public License v3.0 or later](LICENSE)** (`GPL-3.0-or-later`). All upstream components (`gaze`, `gaze-gui`, `pam_gaze.so`, `gaze-gnome-extension`, desktop integrations, and `com.gundulabs.Gaze` D-Bus protocol) remain drop-in compatible. On 2026-12-04 the fork was synced with upstream `main` (`e2f7d0f`, after v0.6.0). [View this fork's changes over upstream `main` →](https://github.com/GunduLabs/gaze/compare/main...hamza-gouda1:gaze-turbo:main)
>
> **Merged upstream**: Five changes from this fork are now part of **[GunduLabs/gaze](https://github.com/GunduLabs/gaze)**. Four shipped in **[v0.6.0](https://github.com/GunduLabs/gaze/releases/tag/v0.6.0)**: [#1099](https://github.com/GunduLabs/gaze/pull/1099) (lazy-loaded sessions & thread pool), [#1100](https://github.com/GunduLabs/gaze/pull/1100) (zero-copy IR & scratch tensors), [#1101](https://github.com/GunduLabs/gaze/pull/1101) (by-path PipeWire V4L2 & parallel D-Bus), and [#1102](https://github.com/GunduLabs/gaze/pull/1102) (direct V4L2 `GREY` IR capture). IR camera wake pre-warm, [#1119](https://github.com/GunduLabs/gaze/pull/1119), was merged into upstream `main` after v0.6.0, with extra hardening from the maintainer. The strobe liveness changes, including single-frame mode, and the local install scripts are only in this fork. The benchmarks below measure this fork, not upstream.

## Measured Benchmarks

> [!NOTE]
> These figures come from builds of this fork made on 2026-11-28 and 2026-11-29, before the 2026-12-04 sync with upstream `main`. They have not been re-measured since the sync, which brought in the maintainer's later camera and daemon changes.

Measured on **ASUS TUF Gaming F16 FX608JHR** (Intel Core i7-14650HX 16c/24t, UVC 1.50 strobing `GREY` 640×360 @ 15.0 fps IR camera `3277:0096`, `liveness.enabled = true`, `encrypt_templates = true`, `unlock_gnome_keyring = true`):

### End-to-End Performance & Daemon Footprint

| Stage / Metric | Stock `gazed` v0.5.3 (IR-only) | Gaze Turbo (Default 2-Frame Strobe) | Gaze Turbo (`--single-frame-strobe`) |
| --- | --- | --- | --- |
| **Suspend/wake unlock (`PrepareForSleep` pre-warm)** | 777–896 ms *(spikes >2 s)* | Supported *(2-frame strobe)* | **`165.8 ms`** *(`Claim` → `Release`; `152.6 ms` from `VerifyStart`, `drained=4`)* |
| **Real PAM unlock (`Login` / `ScreenLock` / `sudo`)** | 777–896 ms *(spikes >2 s)* | **~435 ms** | **`309.9–318.1 ms`** *(Login `309.9–312.9 ms`, Lock `318.1 ms`, `sudo` `309.9–315.1 ms`)* |
| **Warm unlock (`gaze test --verbose`)** | 777–896 ms *(spikes 2019–4988 ms)* | **`431–452 ms`** *(13/13 runs, median 437 ms, 99.3–99.9% IR)* | **`331–348 ms`** *(best `331 ms`, median `337 ms`, 99.2–99.9% IR)* |
| `VerifyStart` target resolution | ~220 ms *(`libcamera` + `GstDeviceMonitor`)* | **`~5–8 ms`** *(0 probes)* | **`~5–8 ms`** *(0 probes)* |
| Cold-idle V4L2 open *(>2 s USB idle)* | ~267 ms *(GStreamer + USB suspend)* | **`1.6–2.0 ms`** *(`--usb-wake`, boot-persistent)* | **`1.6–2.0 ms`** *(`--usb-wake`, boot-persistent)* |
| Warm V4L2 open | ~267 ms *(GStreamer pipeline)* | **`1.4–2.0 ms`** | **`1.4–2.0 ms`** |
| Daemon model load *(IR-only startup)* | 5 ONNX sessions | **2 ONNX sessions (`344–400 ms`)** | **2 ONNX sessions (`344–400 ms`)** |
| Threads (`NLWP` / `TasksCurrent`) | 65 | **`8` idle / `10` active** *(-85%)* | **`8`** *(-88%)* |
| Virtual memory (`VSZ`) | 4.56 GiB *(`4,785,780 KiB`)* | **`261 MiB`** *(`267,516 KiB`, -94%)* | **`261 MiB`** *(-94%)* |
| Memory *(RSS / cgroup / swap)* | 126 MiB RSS / 130.1 MB peak / 149 MB swap | **`80.9–95.1 MiB` RSS / `75.8 MB` peak / `0 B` swap** | **`47.4 MB` idle cgroup / `54.0 MB` peak / `0 B` swap** |

### Millisecond Anatomy of a `312.5 ms` Real PAM (`sudo` / `gdm-face`) Unlock (`--single-frame-strobe`)

| Pipeline Phase | Elapsed | Share | Notes |
| --- | ---: | ---: | --- |
| D-Bus `Claim` + concurrent UPower/`logind` checks + V4L2 `open`/`STREAMON` (`2.0 ms`) | **`15.0 ms`** | 5% | Direct by-path + `ioctl` setup |
| UVC sensor boot → `frame 0` (`Lit`) | **`228.8 ms`** | **73%** | Hardware silicon floor *(raw Python `mmap` probe: `231.3 ms`)* |
| `frame 0` SCRFD + ArcFace inference (~30 ms) overlapped inside `frame 1` (`StrobeDark`, 66.7 ms) + `VerifyMatch`/`Release` (`2.0 ms`) | **`68.7 ms`** | **22%** | `1 / 15.0 fps = 66.7 ms` hardware framerate floor + IPC reply |

*(On `3277:0096`, `295.5 ms` (**94.6%**) is fixed physical camera startup (`228.8 ms`) + `15 fps` strobe cadence (`66.7 ms`), leaving only **`~17 ms`** of software overhead. On systems with suspend/resume enabled, wake pre-warm hides the `228.8 ms` camera startup behind display wake-up.)*

### Millisecond Anatomy of a `165.8 ms` Suspend/Wake Unlock (`Tier C` Pre-Warm, `--single-frame-strobe`)

| Pipeline Phase | Elapsed | Share | Notes |
| --- | ---: | ---: | --- |
| `PrepareForSleep(false)` wake pre-warm | *background* | — | Warms `/dev/video2` during display resume (`warm_age_ms=2313`) |
| D-Bus `Claim` → `VerifyStart` | **`13.2 ms`** | 8% | Concurrent UPower/`logind` checks |
| Adopt pre-warmed V4L2 IR handle | **`0.36 ms`** | <1% | `check_trusted_node` + `drained=4` stale frames |
| `Adopted` → fresh `Lit` frame | **`83.1 ms`** | **50%** | Down from `228.8 ms` cold open *(saves `145.7 ms`)* |
| `Lit` frame → `StrobeDark` (`66.7 ms`) + `VerifyMatch`/`Release` (`2.5 ms`) | **`69.2 ms`** | **42%** | `~5×` faster than stock `777–896 ms` |
| **Total (`Claim` → `Released`)** | **`165.8 ms`** | **100%** | **`152.6 ms`** from `VerifyStart` |

## Engineering Optimizations

1. **Zero-Probe PipeWire V4L2 Resolution (`crates/gaze-vision/src/camera/source.rs`, `mod.rs`)** *(merged upstream in [#1101](https://github.com/GunduLabs/gaze/pull/1101))*
   - Resolves `pipewiresrc target-object=v4l2_input.*` directly via `/dev/v4l/by-path` and `VIDIOC_QUERYCAP` (`V4L2_CAP_VIDEO_CAPTURE`) before spawning `GstDeviceMonitor` or initializing `libcamera`.
   - Defers `gstreamer::init()` out of direct V4L2 authentication paths, cutting per-unlock device setup from ~220 ms to ~5–8 ms.

2. **Direct Linux V4L2 `mmap` IR Capture Backend (`crates/gaze-vision/src/camera/v4l2.rs`, `mod.rs`)** *(merged upstream in [#1102](https://github.com/GunduLabs/gaze/pull/1102))*
   - Captures uncompressed 8-bit `V4L2_PIX_FMT_GREY` IR streams directly via `VIDIOC_G_FMT`/`REQBUFS`/`MMAP`/`STREAMON` and `poll()`/`VIDIOC_DQBUF`, expanding grayscale pixels straight into horizontally mirrored `CV_8UC3` frames with instant `VIDIOC_STREAMOFF` teardown.
   - Preserves `check_trusted_node` physical-device checks and falls back automatically to GStreamer (`v4l2src` / `libcamera`) for non-`GREY`, YUY2-quirk, or virtual bridge devices.

3. **Active-IR Strobe Liveness & Verification Framing (`crates/gazed/src/liveness.rs`, `verify.rs`, `crates/gaze-vision/src/face.rs`)** *(fork only)*
   - Adds `IrStrobeTracker` to confirm physical 850 nm active-IR emitter modulation (`StrobeDark` vs `Lit` luminance delta ≥ 15), requiring 1 confirmed moving eye-landmark pair (vs 2 on non-strobing cameras) while still rejecting static photos/displays.
   - Adds full-window cumulative eye-displacement checks so gentle natural micro-motion across 3+ frames passes instead of resetting on each pair.
   - Relaxes verification-only bounding-box edge clipping margin (`1.5%`) while keeping strict `5.0%` centering/edge checks during enrollment (`add-face` / `refine-face`), preventing multi-second edge-clip stalls.

4. **Shared ONNX Runtime Global Thread Pool (`crates/gaze-vision/src/inference/mod.rs`, `runtime.rs`)** *(merged upstream in [#1099](https://github.com/GunduLabs/gaze/pull/1099))*
   - Scales ONNX Runtime intra-op CPU threads up to `4` (`available.clamp(1, 4)` instead of clamping to `2`) inside a **single shared `GlobalThreadPoolOptions`** with `inter_threads = 1` and `spin_control = false` instead of spawning separate 4-thread pools per ONNX session.

5. **Lean Linux RAM & Thread Pool Diet (`crates/gazed/src/main.rs`, `daemon/mod.rs`, `config.rs`, `core/config`)** *(merged upstream in [#1099](https://github.com/GunduLabs/gaze/pull/1099))*
   - Lazy-loads RGB (`rgb.detector`, `rgb.recognizer`) and `minifasnet_v2.onnx` sessions only when `[cameras].rgb` is configured, avoiding 3 unused ONNX sessions in IR-only deployments (while still hot-reloading them if config changes at runtime).
   - Bounds Tokio to `worker_threads = 2`, OpenCV/TBB to `set_num_threads(1)`, and glibc `MALLOC_ARENA_MAX=2` in the systemd override — shrinking `gazed` from **65 threads / 4.56 GiB VSZ** down to **8–10 threads / 261 MiB VSZ** with **0 B swap**.

6. **Zero-Copy Monochrome IR Detection & Scratch Tensor Reuse (`crates/gaze-vision/src/detect.rs`, `face.rs`, `crates/gazed/src/recognize.rs`)** *(merged upstream in [#1100](https://github.com/GunduLabs/gaze/pull/1100))*
   - Skips redundant per-frame `COLOR_BGR2RGB` allocation/conversion when `detect_with_color` verifies monochrome IR pixels (`B == G == R`).
   - Reuses pre-allocated `resized_buf` / `input_buf` tensors inside `FaceDetector` and `FaceRecognizer`, eliminating ~3.9 MB/frame of >128 KB glibc `mmap`/`munmap` churn during verification.

7. **Strobe Motion Tuning, Opt-In Single-Frame Strobe & USB Wake Helper (`crates/gazed/src/liveness.rs`, `verify.rs`, `scripts/install-local.sh`)** *(fork only)*
   - Tunes `IrStrobeTracker` eye-motion ratio (`STROBE_EYE_MOTION_RATIO = 0.012`) once physical strobe modulation is confirmed, preventing multi-frame stillness stalls.
   - Adds an opt-in single-frame strobe mode (`--single-frame-strobe` / `GAZE_TURBO_SINGLE_FRAME_STROBE=1`, **OFF by default**) requiring confirmed physical strobe delta (`>= 15`) plus strong cosine similarity (`>= 0.70`), and handles `Lit → StrobeDark` sensor phase order (`c049db1`) so a verified `frame 0` (`Lit`) unlocks immediately on `frame 1` (`StrobeDark`).
   - Adds `--usb-wake <VID:PID>` to `scripts/install-local.sh` to install an idempotent udev rule disabling USB autosuspend for the IR camera (`power/control=on`), eliminating ~93 ms cold USB resume latency without modifying `/etc/gaze/config.toml`.

8. **Zero-Alloc Raw-GREY Dark-Frame Fast Path, Concurrent D-Bus Checks, Wake Pre-Warm & Boot-Persistent `uvcvideo` Wake (`crates/gaze-vision/src/camera/v4l2.rs`, `mod.rs`, `face.rs`, `crates/gazed/src/daemon/access.rs`, `watch.rs`, `verify.rs`, `scripts/install-local.sh`)** *(dark-frame path merged in [#1102](https://github.com/GunduLabs/gaze/pull/1102), D-Bus checks in [#1101](https://github.com/GunduLabs/gaze/pull/1101), wake pre-warm in [#1119](https://github.com/GunduLabs/gaze/pull/1119); the `uvcvideo` udev rule is fork only)*
   - `V4l2IrCamera::poll_ir_sample`, `Camera::next_ir_sample_interruptible`, and `IrDarkFrameGate::classify_luma` compute mean luma directly on raw 8-bit `GREY` buffers and skip ~691 KB BGR allocation on dark frames.
   - Parallelizes UPower `LidIsPresent`/`LidIsClosed` and pre-capture `logind`/lid/seat D-Bus checks via `tokio::join!`.
   - Adds event-driven `PrepareForSleep(false)` IR camera wake pre-warm (`WakePrewarm`, `4.0 s` `WARM_IR_TTL` auto-expiry) with `drain_stale_frames()` anti-replay enforcement on adoption.
   - Updates `--usb-wake` in `scripts/install-local.sh` to also match `ACTION=="bind", ENV{DEVTYPE}=="usb_interface", DRIVER=="uvcvideo"` so Linux `uvc_probe()` cannot reset `power/control` back to `auto` after reboot.

## Security & Compatibility

- **Trusted physical capture preserved**: Direct V4L2 `mmap` is used only after `resolve_privileged_node` + `check_trusted_node` verify a physical USB/PCI/ACPI camera node.
- **Default anti-spoofing is less strict than upstream**: `liveness.enabled = true` and eye-motion checks remain on by default, but when `ir_model` is off, a confirmed IR strobe (`>= 15` luminance delta) reduces the minimum from 2 frame pairs to 1, and the required motion ratio from `0.02` to `0.012`. Without a confirmed strobe, the minimums stay at 2 pairs and `0.02`. With 3 or more frames, total movement between the first and last frames also counts in either case. It also counts when `ir_model` is on, which otherwise still requires 2 pairs, `0.02`, and a passing model score.
- **Templates and keyring**: `unlock_gnome_keyring` and TPM-sealed AES-256-GCM templates work without re-enrollment.
- **Wake pre-warm invariants**: Pre-warmed V4L2 handles are only opened on `PrepareForSleep(false)` when not sleeping, at least one session is locked, the lid is open, and no camera lease is held (the lease is held while the camera opens, and a newer suspend or wake cancels the attempt); they auto-expire after `4.0 s`, are re-validated via `check_trusted_node`, and drain queued frames (`drain_stale_frames()`) before verification to block stale-frame replay.
- **Hardening options**: `--single-frame-strobe` is opt-in (off by default) and trades 2-frame eye micro-motion for ~130 ms lower latency while keeping active-IR strobe delta (`>= 15`) and stricter similarity (`>= 0.70`). For stricter threat models, keep the default 2-frame strobe mode, enable `[liveness] ir_model = true` / `[auth] require_attention = true`, and use full-disk encryption (LUKS) for `/var/lib/gaze`.
- **Drop-in daemon replacement**: Side-by-side install at `/usr/local/bin/gazed` leaves `/usr/bin/gazed` and `/etc/gaze/config.toml` untouched so `gaze doctor --verbose` stays completely clean.

## Build, Local Install & Rollback

```bash
# Build release daemon
cargo build --release -p gazed

# Install with default 2-frame strobe liveness (~431–452 ms) + USB autosuspend wake
./scripts/install-local.sh --usb-wake 3277:0096

# Or opt in to single-frame strobe unlock (~166 ms wake / ~310–318 ms PAM / ~331–348 ms CLI after confirmed strobe + match >= 0.70)
./scripts/install-local.sh --skip-build --single-frame-strobe --usb-wake 3277:0096

# Verify active binary, memory, threads, and configuration
ps -C gazed -o pid,rss,vsz,nlwp,pmem,cmd
systemctl show gazed -p ActiveState -p ExecStart -p MemoryCurrent -p MemoryPeak -p MemorySwapCurrent -p TasksCurrent
gaze doctor --verbose

# Roll back cleanly to stock /usr/bin/gazed (also removes the USB wake udev rule) at any time
./scripts/rollback-stock.sh
```

---

## Upstream Gaze Documentation

<div align="center">

<img src="packaging/gui/com.gundulabs.Gaze.svg" alt="Gaze icon" width="120" />

# Gaze

**Facial authentication for Linux**

[![CI](https://github.com/gundulabs/gaze/actions/workflows/ci.yml/badge.svg)](https://github.com/gundulabs/gaze/actions/workflows/ci.yml)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

[Documentation](https://gaze.gundulabs.com) · [Install](https://gaze.gundulabs.com/guide/installation) · [Development](https://gaze.gundulabs.com/guide/development)

</div>

---

> [!NOTE]
> Gaze includes local liveness anti-spoofing checks and supports infrared (IR) cameras. In high-security environments, we recommend keeping your usual system authentication enabled as a fallback.

Facial authentication for Linux with on-device face recognition, PAM integration, and tools for login, lock screen, sudo, and desktop management.

## Install

```bash
curl -fsSL https://gaze.gundulabs.com/install.sh | sh
```

The installer sets up the Gaze daemon, CLI, and GUI. On openSUSE Tumbleweed (x86_64), it uses the native `zypper` package manager and Gaze's Tumbleweed-specific RPM repository.

It chooses desktop integration based on your session: GNOME gets the GNOME Shell extension, Cinnamon gets `gaze-cinnamon-extension`, KDE Plasma gets `gaze-kde`, Quickshell Omarchy gets `gaze-omarchy`, and Hyprland with hyprlock gets `gaze-hyprlock`. On other desktops, the installer skips desktop-specific packages rather than pulling in GNOME Shell.

Follow the installer's final status. If a reboot is requested, reboot before running `gaze setup`. Manual desktop activation is covered in the [installation guide](https://gaze.gundulabs.com/guide/installation).

<details>
<summary>Manual install (Debian/Ubuntu, Fedora/openSUSE RPM systems, Arch/Manjaro/CachyOS)</summary>

**Debian / Ubuntu**

Each apt suite carries only the builds for that release: `noble` (Ubuntu 24.04), `questing` (Ubuntu 25.10), `resolute` (Ubuntu 26.04), `stonking` (Ubuntu 26.10), `trixie` (Debian 13), `forky` (Debian 14, testing).

```bash
sudo mkdir -p --mode=0755 /usr/share/keyrings
curl -fsSL https://packages.gundulabs.com/keys/gundulabs-repo.gpg \
  | sudo tee /usr/share/keyrings/gundulabs-archive-keyring.gpg >/dev/null
suite="$(. /etc/os-release && echo "${VERSION_CODENAME:-$UBUNTU_CODENAME}")"
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/gundulabs-archive-keyring.gpg] https://packages.gundulabs.com/deb $suite main" \
  | sudo tee /etc/apt/sources.list.d/gundulabs.list >/dev/null
sudo apt update
sudo apt install gaze gaze-gui
```

**Fedora and compatible DNF systems**

```bash
sudo rpm --import https://packages.gundulabs.com/keys/gundulabs-repo.asc
sudo tee /etc/yum.repos.d/gundulabs.repo >/dev/null <<'EOF'
[gundulabs]
name=Gundu Labs
baseurl=https://packages.gundulabs.com/rpm/fedora/$releasever/$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://packages.gundulabs.com/keys/gundulabs-repo.asc
EOF
sudo dnf makecache
sudo dnf install gaze gaze-gui
```

**Fedora OSTree (Silverblue / Bazzite / Kinoite)**

```bash
sudo tee /etc/yum.repos.d/gundulabs.repo >/dev/null <<'EOF'
[gundulabs]
name=Gundu Labs
baseurl=https://packages.gundulabs.com/rpm/fedora/$releasever/$basearch
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=https://packages.gundulabs.com/keys/gundulabs-repo.asc
EOF
sudo rpm-ostree install gaze gaze-gui
```

**Fedora via Copr** (alternative to the repository above; do not enable both)

```bash
sudo dnf install dnf-plugins-core
sudo dnf copr enable gundulabs/gaze
sudo dnf install gaze gaze-gui
```

Manual Fedora package installs do not select Gaze's authselect profile. Check
the active profile first with `sudo authselect current`, then follow the
[Fedora PAM instructions](https://gaze.gundulabs.com/guide/pam#fedora-and-compatible-rpm-systems).
Selecting Gaze with `--force` replaces the active profile and feature
selection, so preserve features you rely on and do not switch from `sssd` or a
custom authentication profile blindly. On OSTree systems, reboot after
`rpm-ostree install` before configuring PAM.

**openSUSE Tumbleweed (x86_64)**

```bash
sudo rpm --import https://packages.gundulabs.com/keys/gundulabs-repo.asc
sudo tee /etc/zypp/repos.d/gundulabs.repo >/dev/null <<'EOF'
[gundulabs]
name=Gundu Labs
baseurl=https://packages.gundulabs.com/rpm/opensuse/tumbleweed/$basearch
enabled=1
autorefresh=1
type=rpm-md
gpgcheck=1
gpgkey=https://packages.gundulabs.com/keys/gundulabs-repo.asc
EOF
sudo zypper refresh
sudo zypper install gaze gaze-gui
```

**Arch / Manjaro / CachyOS**

```bash
# Requires an AUR helper such as yay or paru. yay shown here.
yay -S --needed gaze-bin gaze-gui-bin
```

**Flatpak (GUI only; also install one of the system packages above for the `gazed` daemon)**

```bash
flatpak install --from https://packages.gundulabs.com/flatpak/com.gundulabs.Gaze.flatpakref
```

On openSUSE Tumbleweed, the RPM post-install script enables Gaze in the shared PAM stack. If needed, reapply that setting with `sudo pam-config --add --gaze && sudo pam-config --update`.

For GNOME lock screen face unlock after a manual package install, also install `gaze-gnome-extension` (`gaze-gnome-extension-bin` on Arch) and reboot. Then run `gnome-extensions enable gaze@gundulabs.com` and `gsettings set org.gnome.shell.extensions.gaze enable-face-authentication true` from your GNOME session. On Cinnamon, install `gaze-cinnamon-extension` and enable it from **System Settings → Extensions**; see the [Cinnamon guide](https://gaze.gundulabs.com/guide/cinnamon). On KDE Plasma, install `gaze-kde` (`gaze-kde-bin` on Arch) to enable hands-free lock screen face unlock and add a Gaze page to System Settings; see the [KDE guide](https://gaze.gundulabs.com/guide/kde).

</details>

<details>
<summary>Nix / NixOS (flake)</summary>

The repo is a Nix flake with packages (`gaze`, `gaze-gui`, `gaze-gnome-extension`, `gaze-cinnamon-extension`) and a NixOS module that configures the daemon, D-Bus/polkit, and PAM declaratively:

```nix
# flake.nix inputs
inputs.gaze.url = "github:GunduLabs/gaze";

# NixOS configuration
imports = [ inputs.gaze.nixosModules.default ];
services.gaze = {
  enable = true;
  gui.enable = true;
};
```

See the [Nix & NixOS guide](https://gaze.gundulabs.com/guide/nixos) for module options, GNOME lock screen setup, hyprlock, and home-manager usage.

</details>

Reboot when requested by the installer, after staging OSTree packages, or to activate a newly installed GNOME extension.

## Quick start

```bash
gaze setup  # check camera, enroll, test, and check desktop integration
```

Or open `gaze-gui` and follow the setup checklist. Defaults are ready to use; open `gaze config` only when you want to change a setting.

## How it works

Gaze's daemon (`gazed`) communicates over DBus. When PAM, the GNOME lock screen extension, or the CLI requests authentication, the daemon captures a frame from your webcam, detects and aligns your face, then uses an ONNX model to create an embedding and compare it with your enrolled profiles.

Everything stays on your machine: Gaze processes faces locally and stores embeddings on disk. It does not transmit face data anywhere.

```
Camera → Face Detection (SCRFD) → Alignment → Embedding (ArcFace) → Match → Liveness (MiniFASNet-V2)
```

## Components

| Component | Description |
|-----------|-------------|
| `gazed` | System daemon exposing `com.gundulabs.Gaze` on DBus |
| `gaze` | CLI for enrollment and authentication (crate: `gaze-cli`) |
| `gaze-gui` | GTK4/Adwaita graphical application |
| `pam-gaze` | PAM module for login/lock screen integration. Asks `gazed` over DBus; links no camera or inference code |
| `gaze-security` | TPM sealing and the privileged credential store behind template encryption and keyring unlock |
| `gaze-gnome-extension` | GNOME Shell extension for lock screen and GDM auth |
| `gaze-cinnamon-extension` | Cinnamon Spices extension for lock screen and PolKit auth |
| `gaze-kde` | KDE Plasma lock screen wiring and a Gaze page in System Settings |
| `gaze-omarchy` | Omarchy Quickshell lock plugin with independent password, fingerprint and face authentication |
| `gaze-hyprlock` | PAM service for hyprlock face unlock on Hyprland |

## Configuration

```toml
# /etc/gaze/config.toml
[inference]
execution_provider = "cpu" # cpu | auto | openvino | vitis
device = "cpu"             # auto/vitis: npu; openvino: cpu | gpu | npu

[security]
level = "medium"    # low | medium | high | maximum | custom

[cameras]
rgb = "primary"
dark_luma_threshold = 20

[auth]
abort_if_ssh = true
abort_if_lid_closed = true

[enrollment]
max_templates = 2
min_face_size_ratio = 0.25

[liveness]
enabled = true
threshold = 0.8

[storage]
encrypt_templates = true    # requires a usable TPM 2.0
unlock_kwallet = false # optional TPM-backed KDE wallet unlock
unlock_gnome_keyring = false # unlock the GNOME keyring after a GDM or greetd face login
```

Standard builds support Intel OpenVINO and AMD Ryzen AI NPU runtimes, but use
the CPU by default. To enable acceleration, install the vendor drivers and
runtime, register it under `/usr/lib/gaze/runtimes`, and set `auto/npu`. Then
restart `gazed` and run `gaze doctor --benchmark`.
See the [hardware acceleration guide](https://gaze.gundulabs.com/guide/acceleration) for supported hardware,
SDK installation, CPU fallback, and precision validation.

See the [configuration guide](https://gaze.gundulabs.com/guide/configuration) for all options.

## CLI usage

```
gaze add-face <name>         Enroll a new face
gaze refine-face <name>      Add samples to an existing enrollment
gaze setup                   Guided first-run setup
gaze test                    Test face recognition
gaze test --verbose          Include detailed metrics
gaze test --silent           Test silently (exit code only)
gaze list-faces              List enrolled faces
gaze rename-face <old> <new> Rename a face
gaze remove-face <name>      Remove a face
gaze clear-user              Remove all face data for current user
gaze config                  Settings menu with review and save
gaze config --show           Print current config and exit
gaze keyring                 Enroll optional TPM-backed GNOME Keyring unlock
gaze keyring --forget        Remove the stored GNOME Keyring credential
gaze keyring --kwallet       Enroll optional TPM-backed KDE KWallet unlock
gaze doctor                  Show actionable setup problems
gaze doctor --verbose        Show every diagnostic check
gaze doctor --benchmark      Also measure detector/recognizer/liveness inference speed
gaze uninstall               Completely remove Gaze (packages, PAM, config, models, data)
gaze uninstall -y            Skip confirmation prompt
```

Enrollment starts with a straight-on reference. Gaze then asks you to make small
up, down, left, and right movements relative to that pose.

## Building from source

**Dependencies:** Rust 1.92+, [`just` 1.51+](https://github.com/casey/just), [`nfpm`](https://nfpm.goreleaser.com)

```bash
# Ubuntu/Debian
sudo apt install build-essential pkg-config clang libclang-dev \
  libopencv-dev libv4l-dev libpam0g-dev libtss2-dev libssl-dev \
  libgtk-4-dev libadwaita-1-dev \
  libcairo2-dev libglib2.0-dev libgdk-pixbuf-2.0-dev libpango1.0-dev libgraphene-1.0-dev \
  libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev \
  gstreamer1.0-plugins-base gstreamer1.0-plugins-good gstreamer1.0-pipewire \
  gettext
```

For `just package`, install the additional KDE build dependencies listed in the
[development guide](https://gaze.gundulabs.com/guide/development#additional-dependencies-for-package-builds).
Ubuntu 24.04 uses `GAZE_KCM=legacy` for `deb` packages.

```bash
# Build
just build-rust

# The same build includes Intel and AMD NPU provider adapters
# Vendor drivers and runtimes are installed separately; see the hardware acceleration guide

# Package
just package <deb | rpm | archlinux>
```

See the [development guide](https://gaze.gundulabs.com/guide/development) for more.

## Repository layout

| Directory | Contents |
| --- | --- |
| `crates/` | Rust daemon, CLI, GUI, shared libraries, and PAM modules |
| `integrations/` | GNOME Shell, Cinnamon, KDE, and Omarchy source |
| `packaging/` | Package definitions, lifecycle hooks, and installed system configuration |
| `scripts/` | Development helpers and integration test harnesses |
| `docs/` | User and contributor documentation |

The root `Cargo.toml`, `Justfile`, and `flake.nix` coordinate the workspace.

## License

Gaze is free software licensed under the [GNU General Public License, version 3 or later](LICENSE) (`GPL-3.0-or-later`).

```
Gaze - Facial authentication for Linux
Copyright (C) 2026 Gundu Labs <maintainers@gundulabs.com>

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation, either version 3 of the License, or (at your option) any later
version.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with
this program. If not, see <https://www.gnu.org/licenses/>.
```

Contributions are accepted under the same license.
