#!/usr/bin/env bash
# Godot Web-Export builder fuer den MCM 3D-Client.
#
# Produces: godot-3d/exports/{index.html, index.js, index.wasm, index.pck,
#           index.png, index.audio.worklet.js, index.audio.position.worklet.js}
#           plus .gz and .br next to every .wasm, .js and .pck (the server
#           serves them precompressed; .br only when `brotli` is installed)
#
# Output ist gitignored (siehe .gitignore: "godot-3d/exports/"). Lokal bauen,
# dann mit dem laufenden Backend serven (FastAPI mountet "/godot/" auf das
# exports-Verzeichnis und setzt COOP/COEP-Headers fuer SharedArrayBuffer).
#
# Usage:
#   scripts/godot-web-export.sh             # release build
#   scripts/godot-web-export.sh -d          # debug build (zeigt console-logs), unkomprimiert
#   scripts/godot-web-export.sh --no-compress    # release build ohne .gz/.br (schneller)
#   scripts/godot-web-export.sh --compress-only  # nur .gz/.br fuer vorhandenen Build
#   scripts/godot-web-export.sh --serve     # build + dev-server auf 8000
#
# Setup-Voraussetzung: Godot 4.6 + Web-Export-Templates installiert. Templates
# kommen mit dem Standard-Godot-Setup (siehe docs/GODOT_HANDOFF.md). Skript
# scheitert mit klarer Meldung wenn was fehlt.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
PROJECT="$REPO_ROOT/godot-3d"
OUTPUT="$PROJECT/exports/index.html"

remove_compressed() {
    rm -f "$PROJECT"/exports/*.{wasm,js,pck}.{gz,br}
}

# Brotli needs minutes for the wasm, which only changes with the Godot version
# or the export preset. Keep a compressed file if it still matches its source.
up_to_date() {
    "$1" -dc "$3" 2>/dev/null | cmp -s - "$2"
}

# Write to a temp name first, so a running server never serves a partial file.
compress_exports() {
    local file pid failed=0 pids=() use_brotli=0
    if command -v brotli >/dev/null 2>&1; then
        use_brotli=1
    else
        echo "[godot-web-export] WARN: 'brotli' fehlt, schreibe nur .gz." >&2
    fi
    echo "[godot-web-export] Compressing (.gz$([[ $use_brotli -eq 1 ]] && echo ' + .br'))"
    for file in "$PROJECT"/exports/*.{wasm,js,pck}; do
        [[ -f "$file" ]] || continue
        up_to_date gzip "$file" "$file.gz" || { gzip -9 -n -c "$file" >"$file.gz.tmp" && mv "$file.gz.tmp" "$file.gz"; } &
        pids+=($!)
        if [[ $use_brotli -eq 1 ]]; then
            up_to_date brotli "$file" "$file.br" || { brotli -q 11 -w 24 -c "$file" >"$file.br.tmp" && mv "$file.br.tmp" "$file.br"; } &
            pids+=($!)
        fi
    done
    for pid in "${pids[@]}"; do
        wait "$pid" || failed=1
    done
    if [[ $failed -ne 0 ]]; then
        echo "ERROR: compression failed." >&2
        return 1
    fi
}

list_output() {
    echo "[godot-web-export] Output:"
    ls -lh "$PROJECT/exports/" | awk 'NR>1 {printf "  %-12s %s\n", $5, $9}'
}

mode="release"
serve=0
compress=1
compress_only=0
for arg in "$@"; do
    case "$arg" in
        -d|--debug)      mode="debug"; compress=0 ;;
        --serve)         serve=1 ;;
        --no-compress)   compress=0 ;;
        --compress-only) compress_only=1 ;;
        *)               echo "WARN: unknown arg '$arg'" >&2 ;;
    esac
done

if [[ $compress_only -eq 1 ]]; then
    if [[ ! -f "$OUTPUT" ]]; then
        echo "ERROR: kein Build unter $PROJECT/exports/." >&2
        exit 2
    fi
    compress_exports
    list_output
    exit 0
fi

if ! command -v godot >/dev/null 2>&1; then
    echo "ERROR: 'godot' nicht im PATH. Install: siehe docs/GODOT_HANDOFF.md." >&2
    exit 2
fi

# Web-Templates muessen am Standard-Pfad liegen, sonst fehlt die .wasm-Quelle.
TPL_ROOT="${HOME}/.local/share/godot/export_templates/4.6.stable"
if [[ ! -f "$TPL_ROOT/web_release.zip" ]]; then
    echo "ERROR: Godot 4.6 Web-Export-Template fehlt unter $TPL_ROOT/web_release.zip." >&2
    echo "Im Godot-Editor: Editor > Manage Export Templates > Download and Install." >&2
    exit 2
fi

mkdir -p "$(dirname "$OUTPUT")"
# Stale compressed files would win over the fresh build. The wasm pair stays,
# it is verified after the build.
rm -f "$PROJECT"/exports/*.{js,pck}.{gz,br}

echo "[godot-web-export] Building Godot Web ($mode) -> $OUTPUT"
if ! godot --headless --path "$PROJECT" "--export-$mode" "Web" "$OUTPUT"; then
    remove_compressed
    echo "ERROR: Godot-Export fehlgeschlagen." >&2
    exit 1
fi

if [[ $compress -eq 1 ]]; then
    compress_exports
else
    remove_compressed
fi
list_output

if [[ "$serve" -eq 1 ]]; then
    echo ""
    echo "[godot-web-export] Starte Backend mit /godot/-Mount auf Port 8000."
    echo "  -> http://localhost:8000/godot/"
    cd "$REPO_ROOT"
    exec uv run uvicorn app.main:app --port 8000 --reload
fi
