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

REMOVE_OVERRIDE=0
for arg in "$@"; do
    case "$arg" in
        --remove-override)
            REMOVE_OVERRIDE=1
            ;;
        -h|--help)
            echo "Usage: $0 [--remove-override]"
            echo "Removes /usr/local/bin/gazed and reverts gazed.service to stock /usr/bin/gazed."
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

TMP_OVERRIDE=""
cleanup() {
    if [ -n "$TMP_OVERRIDE" ]; then
        rm -f "$TMP_OVERRIDE"
    fi
}
trap cleanup EXIT

if [ "$REMOVE_OVERRIDE" -eq 1 ]; then
    run_root sh -c '
        rm -f "$1" "$2" &&
        if [ -f "$3" ]; then
            rm -f "$3" &&
            udevadm control --reload-rules || true
        fi &&
        systemctl daemon-reload &&
        systemctl restart gazed
    ' _ "$BIN_DEST" "$OVERRIDE_FILE" "$UDEV_RULE_FILE"
else
    TMP_OVERRIDE="$(mktemp)"
    cat > "$TMP_OVERRIDE" <<'EOF'
[Service]
MemoryHigh=700M
MemoryMax=1G
EOF
    run_root sh -c '
        rm -f "$1" &&
        if [ -f "$5" ]; then
            rm -f "$5" &&
            udevadm control --reload-rules || true
        fi &&
        install -d -m 0755 -o root -g root "$2" &&
        install -m 0644 -o root -g root "$3" "$4" &&
        systemctl daemon-reload &&
        systemctl restart gazed
    ' _ "$BIN_DEST" "$OVERRIDE_DIR" "$TMP_OVERRIDE" "$OVERRIDE_FILE" "$UDEV_RULE_FILE"
fi

echo "Rolled back gazed to stock /usr/bin/gazed."
