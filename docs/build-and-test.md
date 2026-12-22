# Build and test Cocoon

Only one process can hold the Bose RFCOMM channel. Quit any running Cocoon before launching a new build.

## High-level steps

1. **Quit** the running app (menu bar popover → Quit, or `killall Cocoon`).
2. **Build** a release binary: `swift build -c release`.
3. **Bundle** (optional but recommended): `./scripts/bundle.sh` → creates `Cocoon.app` in the repo root.
4. **Install / run** — either `open Cocoon.app`, or copy to `/Applications` and open from there.
5. **Verify** — menu shows current features; battery % looks right; check `/tmp/cocoon.log` if something fails.

## One-shot script

From the repo root:

```bash
./scripts/rebuild-and-run.sh
```

That quits Cocoon if needed, builds, bundles, installs to `/Applications/Cocoon.app`, clears quarantine on that copy, and opens it.

Useful flags:

| Flag | Effect |
|------|--------|
| `--no-install` | Build + bundle only; open `./Cocoon.app` (do not touch `/Applications`) |
| `--no-open` | Build (and install unless `--no-install`); do not launch |
| `--help` | Print usage |

## Manual commands (same flow)

```bash
killall Cocoon 2>/dev/null || true
swift build -c release
./scripts/bundle.sh
rm -rf /Applications/Cocoon.app && cp -R Cocoon.app /Applications/
xattr -dr com.apple.quarantine /Applications/Cocoon.app 2>/dev/null || true
open /Applications/Cocoon.app
```

## Debugging

```bash
tail -f /tmp/cocoon.log
```

If RFCOMM connect fails after a crash, disconnect/reconnect the headphones in System Settings → Bluetooth, then use **Reconnect** in Settings → Preferences.
