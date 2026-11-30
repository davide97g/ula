#!/bin/sh
# Parse-check every ULA script (autoload names are unknown to --check-only: ignored).
cd "$(dirname "$0")/.."
for f in scripts/ula/*.gd scripts/main.gd tests/*.gd; do
  godot --headless --path . --check-only -s "$f" 2>&1 | grep -A1 "SCRIPT ERROR" | grep -v "^--" | grep -v "Identifier not found: \(Sounds\|Game\)" | grep -B0 -A0 . | grep -v "at: GDScript::reload (res://$f" ;
  godot --headless --path . --check-only -s "$f" 2>&1 | grep -A1 "SCRIPT ERROR" | grep -v "Identifier not found: \(Sounds\|Game\)" | grep -q "SCRIPT ERROR" && echo "  in $f"
done
exit 0
