#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Hamza Gouda
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Reverts systemd's gazed service back to the packaged /usr/bin/gazed binary
# and removes /usr/local/bin/gazed.

set -euo pipefail

BIN_DEST="/usr/local/bin/gazed"
OVERRIDE_DIR="/etc/systemd/system/gazed.service.d"
OVERRIDE_FILE="$OVERRIDE_DIR/override.conf"
UDEV_RULE_FILE="/etc/udev/rules.d/99-gaze-turbo-usb-wake.rules"

for arg in "$@"; do
    case "$arg" in
        --remove-override)
            # Accepted for backward compatibility; rollback now removes override.conf by default.
            ;;
        -h|--help)
            echo "Usage: $0"
            echo "Removes /usr/local/bin/gazed, systemd drop-in override, and USB wake udev rule, reverting gazed.service to stock /usr/bin/gazed."
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 1
            ;;
    esac
done

run_root() {
    if [ "$(id -u)" -eq 0 ]; then
        "$@"
    elif command -v pkexec >/dev/null 2>&1; then
        pkexec "$@"
    else
        sudo "$@"
    fi
}

run_root sh -c '
    rm -f "$1" "$2" &&
    { rmdir "$3" 2>/dev/null || true; } &&
    if [ -f "$4" ]; then
        rm -f "$4" &&
        { udevadm control --reload-rules || true; }
    fi &&
    systemctl daemon-reload &&
    systemctl restart gazed &&
    active=0
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        if systemctl is-active --quiet gazed; then
            active=1
            break
        fi
        sleep 0.5
    done
    if [ "$active" -ne 1 ]; then
        echo "gazed failed to become active after rollback:" >&2
        systemctl status gazed --no-pager >&2 || true
        exit 1
    fi
' _ "$BIN_DEST" "$OVERRIDE_FILE" "$OVERRIDE_DIR" "$UDEV_RULE_FILE"

echo "Rolled back gazed to stock /usr/bin/gazed."
