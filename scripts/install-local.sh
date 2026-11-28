#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Hamza Gouda
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Builds (unless --skip-build is passed) and installs the Gaze Turbo `gazed` daemon
# binary to /usr/local/bin/gazed with a systemd drop-in override, leaving the
# distribution-packaged /usr/bin/gazed untouched for one-command rollback.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BIN_SRC="$REPO_ROOT/target/release/gazed"
BIN_DEST="/usr/local/bin/gazed"
OVERRIDE_DIR="/etc/systemd/system/gazed.service.d"
OVERRIDE_FILE="$OVERRIDE_DIR/override.conf"
UDEV_RULE_FILE="/etc/udev/rules.d/99-gaze-turbo-usb-wake.rules"

SKIP_BUILD=0
SINGLE_FRAME_STROBE=0
USB_WAKE_SPEC=""

usage() {
    cat <<EOF
Usage: $0 [--skip-build] [--single-frame-strobe] [--usb-wake VID:PID]

Options:
  --skip-build            Install existing target/release/gazed without rebuilding
  --single-frame-strobe   Opt in to single-frame unlock when IR strobe + high match confirm (default: off)
  --usb-wake VID:PID      Disable USB autosuspend for camera VID:PID (e.g. 3277:0096) via udev + sysfs
  -h, --help              Show this help text
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --single-frame-strobe)
            SINGLE_FRAME_STROBE=1
            shift
            ;;
        --usb-wake)
            if [ $# -lt 2 ]; then
                echo "Missing VID:PID argument for --usb-wake" >&2
                exit 1
            fi
            USB_WAKE_SPEC="$2"
            shift 2
            ;;
        --usb-wake=*)
            USB_WAKE_SPEC="${1#*=}"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

USB_VID=""
USB_PID=""
if [ -n "$USB_WAKE_SPEC" ]; then
    if ! printf '%s\n' "$USB_WAKE_SPEC" | grep -Eq '^[0-9a-fA-F]{4}:[0-9a-fA-F]{4}$'; then
        echo "Invalid --usb-wake VID:PID '$USB_WAKE_SPEC' (expected 4 hex digits:4 hex digits, e.g. 3277:0096)" >&2
        exit 1
    fi
    USB_VID="$(printf '%s' "${USB_WAKE_SPEC%%:*}" | tr '[:upper:]' '[:lower:]')"
    USB_PID="$(printf '%s' "${USB_WAKE_SPEC##*:}" | tr '[:upper:]' '[:lower:]')"
fi

run_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif command -v pkexec >/dev/null 2>&1; then
        pkexec "$@"
    else
        sudo "$@"
    fi
}

if [ "$SKIP_BUILD" -eq 0 ]; then
    echo "Building release gazed binary..."
    cargo build --release --manifest-path "$REPO_ROOT/Cargo.toml" -p gazed
fi

if [ ! -x "$BIN_SRC" ]; then
    echo "Release binary not found at $BIN_SRC" >&2
    exit 1
fi

TMP_OVERRIDE="$(mktemp)"
TMP_UDEV=""
cleanup() {
    rm -f "$TMP_OVERRIDE"
    if [ -n "$TMP_UDEV" ]; then
        rm -f "$TMP_UDEV"
    fi
}
trap cleanup EXIT

{
    echo "[Service]"
    echo "MemoryHigh=350M"
    echo "MemoryMax=600M"
    echo "Environment=MALLOC_ARENA_MAX=2"
    if [ "$SINGLE_FRAME_STROBE" -eq 1 ]; then
        echo "Environment=GAZE_TURBO_SINGLE_FRAME_STROBE=1"
    fi
    echo "# Gaze Turbo fork binary (stock distro binary remains untouched at /usr/bin/gazed)."
    echo "ExecStart="
    echo "ExecStart=$BIN_DEST"
} > "$TMP_OVERRIDE"

UDEVADM_BIN="$(command -v udevadm || printf '%s' /usr/bin/udevadm)"
if [ -n "$USB_VID" ]; then
    TMP_UDEV="$(mktemp)"
    cat > "$TMP_UDEV" <<EOF
# SPDX-FileCopyrightText: 2026 Hamza Gouda
# SPDX-License-Identifier: GPL-3.0-or-later
ACTION=="add|bind|change", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="$USB_VID", ATTR{idProduct}=="$USB_PID", TEST=="power/control", ATTR{power/control}="on"
ACTION=="bind", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", DRIVER=="uvcvideo", ATTRS{idVendor}=="$USB_VID", ATTRS{idProduct}=="$USB_PID", RUN+="$UDEVADM_BIN trigger --action=change --subsystem-match=usb --property-match=DEVTYPE=usb_device --attr-match=idVendor=$USB_VID --attr-match=idProduct=$USB_PID"
EOF
fi

run_root sh -c '
    bin_src="$1"
    bin_dest="$2"
    override_dir="$3"
    tmp_override="$4"
    override_file="$5"
    tmp_udev="$6"
    udev_file="$7"
    usb_vid="$8"
    usb_pid="$9"

    install -D -m 0755 -o root -g root "$bin_src" "$bin_dest" &&
    install -d -m 0755 -o root -g root "$override_dir" &&
    install -m 0644 -o root -g root "$tmp_override" "$override_file" &&
    if [ -n "$tmp_udev" ]; then
        install -D -m 0644 -o root -g root "$tmp_udev" "$udev_file" &&
        udevadm control --reload-rules &&
        udevadm trigger --subsystem-match=usb --attr-match=idVendor="$usb_vid" --attr-match=idProduct="$usb_pid" || true
        for dev in /sys/bus/usb/devices/*; do
            [ -f "$dev/idVendor" ] && [ -f "$dev/idProduct" ] && [ -w "$dev/power/control" ] || continue
            vid="$(cat "$dev/idVendor" 2>/dev/null || true)"
            pid="$(cat "$dev/idProduct" 2>/dev/null || true)"
            if [ "$vid" = "$usb_vid" ] && [ "$pid" = "$usb_pid" ]; then
                printf "on" > "$dev/power/control"
            fi
        done
    fi &&
    systemctl daemon-reload &&
    systemctl restart gazed
' _ "$BIN_SRC" "$BIN_DEST" "$OVERRIDE_DIR" "$TMP_OVERRIDE" "$OVERRIDE_FILE" "$TMP_UDEV" "$UDEV_RULE_FILE" "$USB_VID" "$USB_PID"

echo "Installed Gaze Turbo daemon to $BIN_DEST and restarted gazed."
if [ -n "$USB_VID" ]; then
    echo "Disabled USB autosuspend for $USB_VID:$USB_PID via $UDEV_RULE_FILE."
fi
