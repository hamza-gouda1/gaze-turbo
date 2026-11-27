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

SKIP_BUILD=0
for arg in "$@"; do
    case "$arg" in
        --skip-build)
            SKIP_BUILD=1
            ;;
        -h|--help)
            echo "Usage: $0 [--skip-build]"
            echo "Builds and installs Gaze Turbo daemon to $BIN_DEST and restarts gazed."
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

if [ "$SKIP_BUILD" -eq 0 ]; then
    echo "Building release gazed binary..."
    cargo build --release --manifest-path "$REPO_ROOT/Cargo.toml" -p gazed
fi

if [ ! -x "$BIN_SRC" ]; then
    echo "Release binary not found at $BIN_SRC" >&2
    exit 1
fi

TMP_OVERRIDE="$(mktemp)"
trap 'rm -f "$TMP_OVERRIDE"' EXIT
cat > "$TMP_OVERRIDE" <<EOF
[Service]
MemoryHigh=700M
MemoryMax=1G
# Gaze Turbo fork binary (stock distro binary remains untouched at /usr/bin/gazed).
ExecStart=
ExecStart=$BIN_DEST
EOF

run_root sh -c '
    install -D -m 0755 -o root -g root "$1" "$2" &&
    install -d -m 0755 -o root -g root "$3" &&
    install -m 0644 -o root -g root "$4" "$5" &&
    systemctl daemon-reload &&
    systemctl restart gazed
' _ "$BIN_SRC" "$BIN_DEST" "$OVERRIDE_DIR" "$TMP_OVERRIDE" "$OVERRIDE_FILE"

echo "Installed Gaze Turbo daemon to $BIN_DEST and restarted gazed."
