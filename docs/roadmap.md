# Roadmap — possible features

Ideas that fit ANChor’s menu-bar + BMAP scope. Not committed work; pick from here when planning a pass.

Sources checked when expanding this list (Dec 2026): [bosectl](https://github.com/aaronsb/bosectl), [QuietDeck](https://github.com/m4rcelnoel/quietdeck), [quietrebellion](https://github.com/MadEyez/quietrebellion), [bose-rfcomm](https://github.com/kaledcorona/bose-rfcomm) (vendor BMAP names), and related desktop tools (devices.bayfield.dev, Juice). Prefer features that stay local, unauthenticated SETGET/START, and snappy in the menu bar.

## High value / natural next steps

- **Wind Block toggle** — expose the `wind` byte already read/written via `[31.10]` (QuietDeck / quietrebellion tray apps surface this)
- **Spatial as a live control** — off / still / motion via `[31.10]` `spatial`, independent of Immersion/Cinema mode tiles (same path bosectl uses)
- **Sidetone control** — Off / Low / Med / High via `[1.11]` (read today; write is unauthenticated SETGET elsewhere)
- **Global hotkeys** — QuietDeck-style: Noise Cancellation / Transparency / Off / CNC bump without opening the menu
- **Lost-connection notification** — QuietDeck posts when the control channel drops while “should be connected”
- **Active source in the bar / tooltip** — show which computer/phone owns A2DP (`[5.1]`), not only in Settings
- **Adaptive Audio (true)** — if a future firmware/`auto_cnc` path appears; today Noise Level is the manual NC↔Transparency blend
- **Shortcuts / Raycast** — URL scheme or CLI so other tools can switch modes (bosectl is the CLI reference)
- **Device picker** — choose among multiple paired Bose devices instead of first match

## Protocol features (BMAP, mostly unauthenticated)

Already mirrored read-only in Settings → Device for several of these; the gap is **controls** and popover placement.

- **Auto play/pause & auto-answer** — toggles for `[1.24]`, `[1.27]` (quietrebellion / Android fork expose these)
- **Device rename** — SETGET `[1.2]` product name
- **Bluetooth pairing mode** — START `[4.8]`
- **Named custom mode slots** — read/write editable profiles via `[31.6]` (slots ~5–10 on QC Ultra 2; bosectl “7 custom slots”)
- **Favorites** — which modes the headset long-press cycles (`[31.8]`); quietrebellion notes writes may Runtime-error without auth on some FW
- **Media transport** — play / pause / skip via `[5.3]` when an A2DP stream is active (ERROR 06 without stream)
- **Volume** — `[5.5]` where the model supports it (speakers/older paths more than QC Ultra 2 HP)
- **Unsolicited status** — investigate Notification block `[9.x]` so headset-button mode changes push into ANChor without waiting for the 15s poll (QuietDeck still polls today)
- **Capability probe** — bose-rfcomm-style “what does this device support?” instead of hardcoding wolverine-only addresses (helps buds / QC45 / NC700)

## Automation & UX

- **macOS Focus integration** — map Focus modes → Noise Cancellation / Transparency / Off (needs Focus APIs / permissions)
- **Per-app rules beyond meetings** — e.g. Transparency for Maps, Noise Cancellation for IDE (user-defined list)
- **Richer low-battery UX** — configurable threshold; case / L / R for earbuds; ~~charging state~~ done via `[2.5]`
- **Battery history (optional)** — devices.bayfield.dev keeps charge curves; only worth it if users want trends, not menu-bar glanceability
- **Menu bar customization** — show CNC level, EQ preset name, or active source in the bar
- **Popover polish** — closer Liquid Glass / macOS Control Center parity, compact vs expanded layouts
- **Better SF Symbol / mode icon set** — especially for Custom and Off

## Platform & packaging

- **Notarized releases** — fewer Gatekeeper hurdles for download users
- **Sparkle / update check** — in-app “update available”
- **Wider device testing** — QC Ultra buds (`edith`/`scotty`), QuietComfort Headphones (`prince`), QC45 (`duran`), NC700 (`goodyear`), QC35 (channel 8 / ANR `[1.6]` — different map than Ultra 2)
- **Linux/Windows** — out of scope while tied to `IOBluetooth`; bosectl / quietrebellion cover those stacks

## Explicitly lower priority / hard

- **Multipoint source switcher** — tried and removed (Dec 2026). `[4.12]` returns Error 4 on QC Ultra 2 FW 10.12.x; pause/`[5.3]` workarounds were unreliable for “Use phone.” Keep read-only multipoint status in Device inspector only.
- **Shortcut button remap** — bosectl can remap on some models; on QC Ultra 2 HP, real SET often needs cloud ECDH auth (SETGET may echo without applying)
- Cloud ECDH auth / Bose account flows for auth-gated `SET` operators
- Full Bose Music feature parity (product tours, cloud sync, voice prompts library)
- USB HID BMAP — firmware / updater path only; not useful for day-to-day control while wireless
- Controlling non-BMAP Bose gear (speakers, soundbars) unless someone owns one and maps RFCOMM

## Done recently (for orientation)

- Headphone battery parsing (QC Ultra 2 HP)
- **Charging indicator** — GET `[2.5] ChargerDetect` (`00`/`01`); green bolt + % in menu bar / popover (note: QuietDeck docs mislabeled charging as `[2.3]`; that address is AuxCable and returns FuncNotSupp on this FW)
- Immersion / Cinema / Off
- Live CNC via `[31.10]`
- EQ presets via `[1.7]`
- Opt-in Meetings → Noise Cancellation
- Low-battery notifications
- Apple-aligned mode names (Noise Cancellation / Transparency / Off)
- Control Center–style SwiftUI popover
- Launch at Login + improved BT/RFCOMM reconnect
- Power Off via `[7.4]`
- Device inspector reads (firmware, multipoint, sidetone, active source, …)
- `scripts/rebuild-and-run.sh` + build docs
- ~~Launch at Login~~ / ~~connection reliability~~ / ~~SwiftUI popover~~ (kept above for history)

When implementing something from this list, prefer extending the existing BMAP session in `BoseManager` / the popover UI and keep the menu-bar workflow snappy. Rebuild with `./scripts/rebuild-and-run.sh` when finishing a feature (see [build-and-test.md](build-and-test.md)).
