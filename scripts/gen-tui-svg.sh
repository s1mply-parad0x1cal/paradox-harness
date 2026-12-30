#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="${PDXH_BIN:-${ROOT_DIR}/pdxh}"
OUT="${1:-${ROOT_DIR}/docs/assets/tui-preview.svg}"
FIXTURE="${ROOT_DIR}/fixtures/inspect.sse"

if [[ ! -x "$BIN" ]]; then
    echo "error: pdxh binary not found at ${BIN}; build with: BLOOD_CPU=generic blood build -o ./pdxh" >&2
    exit 1
fi
if [[ ! -f "$FIXTURE" ]]; then
    echo "error: replay fixture not found at ${FIXTURE}" >&2
    exit 1
fi

TMP_DIR="$(mktemp -d "${TMPDIR:-/tmp}/pdxh-tui-svg.XXXXXXXX")"
cleanup() {
    rm -rf "$TMP_DIR"
}
trap cleanup EXIT

mkdir -p "${TMP_DIR}/xdg_cfg" "${TMP_DIR}/xdg_data" "${TMP_DIR}/ws"
(
    cd "${TMP_DIR}/ws"
    XDG_CONFIG_HOME="${TMP_DIR}/xdg_cfg" XDG_DATA_HOME="${TMP_DIR}/xdg_data" HOME="${TMP_DIR}" \
        "$BIN" replay --json "$FIXTURE" > "${TMP_DIR}/replay.ndjson"
    XDG_CONFIG_HOME="${TMP_DIR}/xdg_cfg" XDG_DATA_HOME="${TMP_DIR}/xdg_data" HOME="${TMP_DIR}" \
        PDXH_ENGINE_PORT=1 "$BIN" doctor --json > "${TMP_DIR}/doctor.json" || true
)

mkdir -p "$(dirname "$OUT")"

python3 - "${TMP_DIR}/replay.ndjson" "${TMP_DIR}/doctor.json" "$OUT" "$ROOT_DIR" <<'PY'
import html
import json
from pathlib import Path
import sys

replay_path, doctor_path, out_path, root_dir = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4]
events = [json.loads(line) for line in open(replay_path) if line.strip()]
doctor = json.loads(open(doctor_path).read())

test_count = 0
for sub in ("src", "tests"):
    base = Path(root_dir) / sub
    if base.is_dir():
        for blood_file in sorted(base.rglob("*.blood")):
            for raw_line in blood_file.read_text(encoding="utf-8").splitlines():
                if raw_line.startswith('test "'):
                    test_count += 1
if test_count <= 0:
    raise SystemExit("error: could not derive native test count from src/ and tests/")

session_ev = next(e for e in events if e["event"] == "session_start")
z0_full = session_ev["zone0_blake3"]
z0_short = z0_full[3:11] if z0_full.startswith("b3-") else z0_full[:8]
receipt_ev = next(e for e in events if e["event"] == "tool_receipt" and e.get("stamp"))
stamp_b3 = receipt_ev["stamp"]

sandbox_badge = "ovl:build"
for chk in doctor.get("checks", []):
    if chk.get("id") == "sandbox.overlay" and chk.get("status") != "PASS":
        sandbox_badge = "memfd:build"

# Deterministic terminal viewport modeled after src/ui/render.blood, populated from
# offline replay/doctor receipts and sanitized of any local host paths or usernames.
lines = [
    ("muted",   "pdxh · s091 · /sessions · /model · /prompts · /trust"),
    ("cyan",    "› Fix engine port range validation in src/config.blood and run unit tests"),
    ("dim",     "- think · 0.8s · ~48 tok  ^O"),
    ("dim",     "  Checking port bounds 1..65535 and verifying zero-copy stamp before patching..."),
    ("normal",  f"• c1  fs_read src/config.blood · {stamp_b3}"),
    ("yellow",  f"BLAKE3 {stamp_b3}"),
    ("yellow",  "--- src/config.blood"),
    ("yellow",  "+++ src/config.blood"),
    ("yellow",  "@@ -11,4 +11,5 @@"),
    ("yellow",  " pub fn engine_port(value: Option<str>) -> u16 fails { Problem } {"),
    ("red",     "-12     let port = std.num.parse_u64(raw) ?? 0"),
    ("green",   "+12     let trimmed = raw.trim()"),
    ("green",   "+13     let port = std.num.parse_u64(trimmed) ?? 0"),
    ("yellow",  "     if port == 0 || port > 65535 || \"$port\" != trimmed { fail .Invalid }"),
    ("muted",   f"After b3-9c41f7e2a0b8412d6f10e3a9 · existed=true  ·  \"fs_edit src/config.blood\""),
    ("normal",  "• c2  fs_edit src/config.blood · committed (WAL pre-image saved for /undo)"),
    ("normal",  f"• c3  shell_exec blood test --engine native · exit 0 · {test_count}/{test_count} passed"),
    ("green",   "• verify  Pass · verifier 127.0.0.1:18080 · 143 ms (tool-free receipts)"),
    ("normal",  f"Updated port trimming in src/config.blood; all {test_count} native tests pass."),
]

colors = {
    "normal": "#e6edf3",
    "muted":  "#8b949e",
    "dim":    "#6e7681",
    "cyan":   "#79c0ff",
    "yellow": "#e3b341",
    "red":    "#ff7b72",
    "green":  "#56d364",
}

svg_parts = [
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 960 610" width="960" height="610" role="img" aria-label="pdxh interactive TUI preview showing collapsible reasoning, BLAKE3 unified diff approval gate, verified receipts, and telemetry status bar">',
    '  <defs>',
    '    <style>',
    '      .mono { font-family: ui-monospace, SFMono-Regular, "SF Mono", Menlo, Consolas, "Liberation Mono", monospace; font-size: 13px; }',
    '      .title { font-family: ui-sans-serif, -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; font-size: 12.5px; font-weight: 600; fill: #8b949e; }',
    '      .bar { font-family: ui-monospace, SFMono-Regular, "SF Mono", Menlo, Consolas, "Liberation Mono", monospace; font-size: 12.5px; font-weight: 700; }',
    '    </style>',
    '  </defs>',
    '  <rect x="0" y="0" width="960" height="610" rx="12" fill="#0d1117"/>',
    '  <rect x="1" y="1" width="958" height="608" rx="11" fill="none" stroke="#30363d" stroke-width="2"/>',
    '  <!-- Terminal Titlebar -->',
    '  <path d="M 2 12 Q 2 2 12 2 L 948 2 Q 958 2 958 12 L 958 38 L 2 38 Z" fill="#161b22"/>',
    '  <line x1="2" y1="38" x2="958" y2="38" stroke="#30363d" stroke-width="1"/>',
    '  <circle cx="22" cy="20" r="5.5" fill="#ff5f56"/>',
    '  <circle cx="40" cy="20" r="5.5" fill="#ffbd2e"/>',
    '  <circle cx="58" cy="20" r="5.5" fill="#27c93f"/>',
    '  <text x="480" y="24" text-anchor="middle" class="title">pdxh — workspace/demo (Linux x86-64 · Blood 0.0.28)</text>',
]

y = 66
line_h = 22
for kind, text in lines:
    fill = colors[kind]
    if kind == "red":
        svg_parts.append(f'  <rect x="18" y="{y - 15}" width="924" height="20" rx="3" fill="#2d1619"/>')
    elif kind == "green" and text.startswith("+"):
        svg_parts.append(f'  <rect x="18" y="{y - 15}" width="924" height="20" rx="3" fill="#12261e"/>')
    escaped = html.escape(text)
    svg_parts.append(f'  <text x="24" y="{y}" class="mono" fill="{fill}" xml:space="preserve">{escaped}</text>')
    y += line_h

# Approval Banner (MuxApprovalGate)
approve_y = y + 12
svg_parts.append(f'  <rect x="18" y="{approve_y}" width="924" height="30" rx="5" fill="#2b210e" stroke="#d29922" stroke-width="1"/>')
svg_parts.append(f'  <text x="28" y="{approve_y + 20}" class="bar" fill="#f2cc60" xml:space="preserve">Approve?  y once   s scope   n reject   N note   · 30s   (.pdxh/approve.sock ready)</text>')

# Composer Row
comp_y = approve_y + 42
svg_parts.append(f'  <rect x="18" y="{comp_y}" width="924" height="32" rx="5" fill="#161b22" stroke="#30363d" stroke-width="1"/>')
svg_parts.append(f'  <text x="28" y="{comp_y + 21}" class="mono" fill="#79c0ff" xml:space="preserve">› ▏</text>')
svg_parts.append(f'  <text x="932" y="{comp_y + 21}" text-anchor="end" class="mono" fill="#6e7681">@ files · ^J newline · /prompts · /help</text>')

# 1-Line Reverse-Video Telemetry Status Bar
bar_y = comp_y + 44
status_left = f"local-coder:18080 chat/{sandbox_badge}"
status_right = f"~1265/32768 3% (92% KV) Z0#{z0_short} T1 OK3"
svg_parts.append(f'  <rect x="18" y="{bar_y}" width="924" height="28" rx="5" fill="#e6edf3"/>')
svg_parts.append(f'  <text x="28" y="{bar_y + 19}" class="bar" fill="#0d1117" xml:space="preserve">{html.escape(status_left)}</text>')
svg_parts.append(f'  <text x="932" y="{bar_y + 19}" text-anchor="end" class="bar" fill="#0d1117" xml:space="preserve">{html.escape(status_right)}</text>')

svg_parts.append('</svg>')

with open(out_path, "w", encoding="utf-8") as f:
    f.write("\n".join(svg_parts) + "\n")

print(f"Generated {out_path} (Z0#{z0_short}, {stamp_b3}, {sandbox_badge}, {test_count}/{test_count} tests)")
PY
