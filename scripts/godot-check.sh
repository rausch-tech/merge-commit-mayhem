#!/usr/bin/env bash
# GDScript- und Szenen-Check fuer den Godot-Client unter godot-3d/.
# Laedt alles einmal in einem Headless-Godot (siehe godot_check.gd), kein
# Editor noetig.
#
# Usage:
#   scripts/godot-check.sh               # importiert Assets, prueft alles
#   scripts/godot-check.sh --no-import   # ohne Import (schneller, wenn .godot/ aktuell ist)
#   scripts/godot-check.sh -v            # komplette Engine-Ausgabe zeigen
#
# Exit-Code 0 wenn alles laedt, 1 wenn mindestens eine Datei scheitert,
# 2 wenn der Check selbst nicht laufen konnte.
# Setup: ~/.local/bin/godot muss auf eine Godot-4.x-Binary zeigen.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT="$(cd "$SCRIPT_DIR/.." && pwd)/godot-3d"

verbose=0
import=1
for arg in "$@"; do
    case "$arg" in
        -v|--verbose) verbose=1 ;;
        --no-import)  import=0 ;;
        *)            echo "ERROR: unbekanntes Argument '$arg'" >&2; exit 2 ;;
    esac
done

if [[ ! -f "$PROJECT/project.godot" ]]; then
    echo "ERROR: kein Godot-Projekt unter $PROJECT." >&2
    exit 2
fi
if ! command -v godot >/dev/null 2>&1; then
    echo "ERROR: godot binary nicht im PATH. Install: siehe docs/GODOT_HANDOFF.md." >&2
    exit 2
fi

log="$(mktemp)"
trap 'rm -f "$log"' EXIT

# Preloads need imported assets, and class_name lookups need the class cache.
if [[ $import -eq 1 ]]; then
    if ! godot --headless --path "$PROJECT" --import >"$log" 2>&1; then
        cat "$log"
        echo "ERROR: Asset-Import fehlgeschlagen." >&2
        exit 2
    fi
fi

rc=0
godot --headless --path "$PROJECT" --script "$SCRIPT_DIR/godot_check.gd" >"$log" 2>&1 || rc=$?

if [[ $verbose -eq 1 ]]; then
    cat "$log"
else
    grep -E '^(OK|FAIL) ' "$log" || true
fi
summary="$(grep -E '^CHECKED [0-9]+ FAILED [0-9]+$' "$log" || true)"
if [[ -z "$summary" ]]; then
    cat "$log"
    echo "ERROR: der Check ist nicht bis zum Ende gelaufen (Exit-Code $rc)." >&2
    exit 2
fi

# A broken autoload or dependency can hide behind a file that still loads.
errors="$(grep -A1 -E 'SCRIPT ERROR|Parse Error|Compile Error|Failed to load' "$log" || true)"
echo ""
if [[ $rc -ne 0 || -n "$errors" ]]; then
    [[ -n "$errors" ]] && echo "$errors"
    echo "FEHLER: $summary"
    exit 1
fi
echo "Alles in Ordnung: $summary"
