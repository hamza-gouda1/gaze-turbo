#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Hamza Gouda
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Non-destructive local benchmark harness for Gaze / Gaze Turbo.
# Measures N runs of `gaze test --verbose`, optional `sudo -k && sudo true` PAM
# timings via journald, USB power/control state, and daemon memory/thread footprint.

set -euo pipefail

LABEL="gaze"
RUNS=10
DELAY="1.5"
PAM_RUNS=0
USB_ID="3277:0096"
JSON_OUT=""

usage() {
    cat <<EOF
Usage: $0 [--label NAME] [--runs N] [--delay SEC] [--pam-runs N] [--usb-id VID:PID] [--json-out FILE]

Options:
  --label NAME      Label for this benchmark run (default: gaze)
  --runs N          Number of warm \`gaze test --verbose\` iterations (default: 10)
  --delay SEC       Seconds to sleep between iterations (default: 1.5)
  --pam-runs N      Optional number of \`sudo -k && sudo true\` PAM runs (default: 0)
  --usb-id VID:PID  USB camera VID:PID for power/control reporting (default: 3277:0096)
  --json-out FILE   Write structured JSON results to FILE
  -h, --help        Show this help text
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --label|--runs|--delay|--pam-runs|--usb-id|--json-out)
            if [ $# -lt 2 ]; then
                echo "Missing value for $1" >&2
                exit 1
            fi
            case "$1" in
                --label) LABEL="$2" ;;
                --runs) RUNS="$2" ;;
                --delay) DELAY="$2" ;;
                --pam-runs) PAM_RUNS="$2" ;;
                --usb-id) USB_ID="$2" ;;
                --json-out) JSON_OUT="$2" ;;
            esac
            shift 2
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

for cmd in gaze systemctl ps python3 awk sed grep; do
    command -v "$cmd" >/dev/null 2>&1 || {
        echo "Missing required command: $cmd" >&2
        exit 1
    }
done

if ! systemctl is-active --quiet gazed; then
    echo "gazed systemd service is not active." >&2
    exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

CPU_MODEL="$(awk -F': ' '/^model name/ { print $2; exit }' /proc/cpuinfo || true)"
KERNEL_REL="$(uname -r)"
GAZE_CLI_VER="$(gaze --version 2>/dev/null || true)"
EXEC_START="$(systemctl show gazed -p ExecStart --value 2>/dev/null || true)"
BIN_PATH="$(printf '%s\n' "$EXEC_START" | sed -n 's/.*path=\([^ ;]*\).*/\1/p')"
if [ -z "$BIN_PATH" ]; then
    BIN_PATH="/usr/bin/gazed"
fi
BIN_SHA256="$(sha256sum "$BIN_PATH" 2>/dev/null | awk '{print substr($1, 1, 12)}' || true)"
SYSTEMD_ENV="$(systemctl show gazed -p Environment --value 2>/dev/null || true)"

USB_VID="${USB_ID%%:*}"
USB_PID="${USB_ID##*:}"
USB_POWER_CONTROL="unknown"
for dev in /sys/bus/usb/devices/*; do
    [ -f "$dev/idVendor" ] && [ -f "$dev/idProduct" ] || continue
    vid="$(cat "$dev/idVendor" 2>/dev/null || true)"
    pid="$(cat "$dev/idProduct" 2>/dev/null || true)"
    if [ "${vid,,}" = "${USB_VID,,}" ] && [ "${pid,,}" = "${USB_PID,,}" ]; then
        USB_POWER_CONTROL="$(cat "$dev/power/control" 2>/dev/null || echo unreadable)"
        break
    fi
done

CLI_RUNS_FILE="$TMP_DIR/cli_runs.jsonl"
: > "$CLI_RUNS_FILE"

for i in $(seq 1 "$RUNS"); do
    out_file="$TMP_DIR/cli_${i}.log"
    rc=0
    gaze test --verbose >"$out_file" 2>&1 || rc=$?
    python3 - "$i" "$rc" "$out_file" >> "$CLI_RUNS_FILE" <<'PY'
import json, re, sys
idx = int(sys.argv[1])
rc = int(sys.argv[2])
text = open(sys.argv[3], "r", errors="replace").read()
m_ms = re.search(r"Face (?:recognized|verification passed):.*?\((\d+)ms\)", text)
elapsed_ms = int(m_ms.group(1)) if m_ms else None
m_liveness = re.search(r"(IR liveness: [^\n]+)", text)
liveness = m_liveness.group(1).strip() if m_liveness else None
m_ir_pct = re.findall(r"\s([0-9]+\.[0-9]+)%\s+✓", text)
ir_pct = float(m_ir_pct[-1]) if m_ir_pct else None
print(json.dumps({
    "run": idx,
    "rc": rc,
    "elapsed_ms": elapsed_ms,
    "ir_pct": ir_pct,
    "liveness": liveness,
}))
PY
    if [ "$i" -lt "$RUNS" ]; then
        sleep "$DELAY"
    fi
done

PAM_RUNS_FILE="$TMP_DIR/pam_runs.jsonl"
: > "$PAM_RUNS_FILE"

if [ "$PAM_RUNS" -gt 0 ]; then
    for i in $(seq 1 "$PAM_RUNS"); do
        sleep "$DELAY"
        t0_ns="$(date +%s%N)"
        rc=0
        sudo -k >/dev/null 2>&1 || true
        if ! sudo -n true >/dev/null 2>&1; then
            sudo true </dev/null >/dev/null 2>&1 || rc=$?
        fi
        t1_ns="$(date +%s%N)"
        wall_ms="$(python3 -c "print(round(($t1_ns - $t0_ns) / 1e6, 1))")"
        python3 - "$i" "$rc" "$wall_ms" >> "$PAM_RUNS_FILE" <<'PY'
import json, sys
print(json.dumps({
    "run": int(sys.argv[1]),
    "rc": int(sys.argv[2]),
    "wall_ms": float(sys.argv[3]),
}))
PY
    done
fi

PS_LINE="$(ps -C gazed -o rss=,vsz=,nlwp= | head -n1 || true)"
RSS_KIB="$(printf '%s' "$PS_LINE" | awk '{print $1+0}')"
VSZ_KIB="$(printf '%s' "$PS_LINE" | awk '{print $2+0}')"
NLWP="$(printf '%s' "$PS_LINE" | awk '{print $3+0}')"
MEM_CURRENT="$(systemctl show gazed -p MemoryCurrent --value 2>/dev/null || echo 0)"
MEM_PEAK="$(systemctl show gazed -p MemoryPeak --value 2>/dev/null || echo 0)"
MEM_SWAP="$(systemctl show gazed -p MemorySwapCurrent --value 2>/dev/null || echo 0)"
TASKS_CURRENT="$(systemctl show gazed -p TasksCurrent --value 2>/dev/null || echo 0)"

python3 - "$LABEL" "$CPU_MODEL" "$KERNEL_REL" "$GAZE_CLI_VER" "$BIN_PATH" "$BIN_SHA256" "$SYSTEMD_ENV" "$USB_ID" "$USB_POWER_CONTROL" "$RSS_KIB" "$VSZ_KIB" "$NLWP" "$MEM_CURRENT" "$MEM_PEAK" "$MEM_SWAP" "$TASKS_CURRENT" "$CLI_RUNS_FILE" "$PAM_RUNS_FILE" "$JSON_OUT" <<'PY'
import json, math, statistics, sys

(
    label, cpu, kernel, cli_ver, bin_path, bin_sha, systemd_env,
    usb_id, usb_power, rss_kib, vsz_kib, nlwp,
    mem_cur, mem_peak, mem_swap, tasks_cur,
    cli_path, pam_path, json_out
) = sys.argv[1:]

cli_rows = [json.loads(line) for line in open(cli_path) if line.strip()]
pam_rows = [json.loads(line) for line in open(pam_path) if line.strip()]

def stats(vals):
    if not vals:
        return None
    s = sorted(vals)
    p95_idx = min(len(s) - 1, math.ceil(0.95 * len(s)) - 1)
    return {
        "n": len(s),
        "min": round(s[0], 1),
        "p50": round(statistics.median(s), 1),
        "p95": round(s[p95_idx], 1),
        "max": round(s[-1], 1),
        "mean": round(statistics.mean(s), 1),
    }

cli_ok = [r["elapsed_ms"] for r in cli_rows if r["rc"] == 0 and r["elapsed_ms"] is not None]
pam_ok = [r["wall_ms"] for r in pam_rows if r["rc"] == 0]

def to_int(v):
    try:
        return int(v)
    except Exception:
        return None

summary = {
    "label": label,
    "cpu": cpu,
    "kernel": kernel,
    "cli_version": cli_ver,
    "binary_path": bin_path,
    "binary_sha256_prefix": bin_sha,
    "systemd_environment": systemd_env,
    "usb_id": usb_id,
    "usb_power_control": usb_power,
    "footprint": {
        "rss_mib": round(int(rss_kib) / 1024.0, 1),
        "vsz_mib": round(int(vsz_kib) / 1024.0, 1),
        "nlwp": int(nlwp),
        "cgroup_current_bytes": to_int(mem_cur),
        "cgroup_peak_bytes": to_int(mem_peak),
        "cgroup_swap_bytes": to_int(mem_swap),
        "tasks_current": to_int(tasks_cur),
    },
    "cli_runs": cli_rows,
    "cli_stats_ms": stats(cli_ok),
    "cli_passed": len(cli_ok),
    "cli_total": len(cli_rows),
    "pam_runs": pam_rows,
    "pam_stats_ms": stats(pam_ok),
    "pam_passed": len(pam_ok),
    "pam_total": len(pam_rows),
}

if json_out:
    with open(json_out, "w") as f:
        json.dump(summary, f, indent=2)

print(f"=== Benchmark: {label} ===")
print(f"Binary: {bin_path} (sha256:{bin_sha}) | USB {usb_id} power/control={usb_power}")
print(f"Env:    {systemd_env or '(none)'}")
cs = summary["cli_stats_ms"]
if cs:
    print(f"CLI:    {summary['cli_passed']}/{summary['cli_total']} pass | min={cs['min']} ms | p50={cs['p50']} ms | p95={cs['p95']} ms | max={cs['max']} ms | mean={cs['mean']} ms")
else:
    print(f"CLI:    {summary['cli_passed']}/{summary['cli_total']} pass (no timing)")
ps = summary["pam_stats_ms"]
if ps:
    print(f"PAM:    {summary['pam_passed']}/{summary['pam_total']} pass | min={ps['min']} ms | p50={ps['p50']} ms | p95={ps['p95']} ms | max={ps['max']} ms")
fp = summary["footprint"]
cur_mb = round(fp["cgroup_current_bytes"] / 1e6, 1) if fp["cgroup_current_bytes"] is not None else "n/a"
peak_mb = round(fp["cgroup_peak_bytes"] / 1e6, 1) if fp["cgroup_peak_bytes"] is not None else "n/a"
swap_b = fp["cgroup_swap_bytes"] if fp["cgroup_swap_bytes"] is not None else "n/a"
print(f"Memory: RSS={fp['rss_mib']} MiB | VSZ={fp['vsz_mib']} MiB | cgroup={cur_mb} MB (peak {peak_mb} MB) | swap={swap_b} B | threads={fp['nlwp']}")
liveness_lines = sorted({r["liveness"] for r in cli_rows if r.get("liveness")})
if liveness_lines:
    print(f"Liveness sample: {liveness_lines[0]}")
PY
