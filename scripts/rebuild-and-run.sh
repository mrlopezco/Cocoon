#!/bin/bash
# Quit any running Cocoon (and leftover ANChor), release-build, bundle,
# optionally install to /Applications, and launch. See docs/build-and-test.md.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

INSTALL=1
OPEN=1

usage() {
    cat <<'EOF'
Usage: ./scripts/rebuild-and-run.sh [options]

  Quit running Cocoon, build release, create Cocoon.app, install to
  /Applications (default), and open the app.

Options:
  --no-install   Do not copy to /Applications; open ./Cocoon.app instead
  --no-open      Build (and install unless --no-install); do not launch
  -h, --help     Show this help
EOF
}

for arg in "$@"; do
    case "$arg" in
        --no-install) INSTALL=0 ;;
        --no-open) OPEN=0 ;;
        -h|--help) usage; exit 0 ;;
        *)
            echo "Unknown option: $arg" >&2
            usage >&2
            exit 1
            ;;
    esac
done

echo "==> Quitting running Cocoon (if any)..."
STOPPED=0
if killall Cocoon 2>/dev/null; then
    STOPPED=1
fi
# Previous product name; only one process can own Bose RFCOMM channel 2.
if killall ANChor 2>/dev/null; then
    STOPPED=1
fi
if [[ "$STOPPED" -eq 1 ]]; then
    sleep 1
    echo "    Stopped."
else
    echo "    None running."
fi

echo "==> Building and bundling..."
"$ROOT/scripts/bundle.sh"

APP_SRC="$ROOT/Cocoon.app"
APP_DST="/Applications/Cocoon.app"

if [[ "$INSTALL" -eq 1 ]]; then
    echo "==> Installing to $APP_DST..."
    rm -rf "$APP_DST"
    rm -rf /Applications/ANChor.app
    cp -R "$APP_SRC" "$APP_DST"
    xattr -dr com.apple.quarantine "$APP_DST" 2>/dev/null || true
    LAUNCH="$APP_DST"
else
    xattr -dr com.apple.quarantine "$APP_SRC" 2>/dev/null || true
    LAUNCH="$APP_SRC"
fi

if [[ "$OPEN" -eq 1 ]]; then
    echo "==> Opening $LAUNCH"
    open "$LAUNCH"
    echo "Done. Debug log: tail -f /tmp/cocoon.log"
else
    echo "Done (not opened). App at: $LAUNCH"
fi
