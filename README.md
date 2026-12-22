# Cocoon

**Bose QuietComfort control from the Mac menu bar.**

Cocoon is a lightweight macOS app that sits in the menu bar and lets you switch listening modes, blend noise cancellation, tweak EQ, and check battery — without opening the Bose Music app.

Cocoon is an independent, unofficial project. It is not affiliated with, endorsed by, or sponsored by Bose Corporation. Bose, QuietComfort, and QC Ultra are trademarks of Bose Corporation, used here only to describe compatible hardware.

![macOS](https://img.shields.io/badge/macOS-13%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![License](https://img.shields.io/badge/License-MIT-green)

### Menu bar

![Cocoon menu bar popover](docs/screenshots/dropdown.png)

### Settings

![Cocoon Settings — Equalizer](docs/screenshots/settings.png)

---

## What you can do

- **Noise Cancellation, Transparency, or Off** — same ideas as Apple’s Control Center, in one click
- **Power Off headphones** — shut them down from the menu bar or Settings (separate from Noise Off)
- **Noise Level slider** — blend between cancellation and transparency (0–10)
- **Spatial Audio** — Bose Immersion and Cinema modes
- **Equalizer** — quick presets (Flat, Bass Boost, Podcast, Bright), a drag-to-tune curve, and two named custom slots
- **Battery in the menu bar** — headphones show one %, earbuds show left / right / case; a green bolt appears while charging
- **Meetings → Noise Cancellation** — optional auto-switch when Zoom, Teams, Webex, or FaceTime is frontmost
- **Launch at Login** — start Cocoon when you sign in
- **Low-battery alerts** — a notification when charge drops to 20% or below, unless the headphones are charging

Settings live in a simple multi-page window: **Audio**, **Equalizer**, **Preferences**, **Device**, and **About**. Everything stays on your Mac: no account, no cloud, no tracking.

---

## Install

1. Download the latest `Cocoon-vX.Y.Z.zip` from [Releases](https://github.com/mrlopezco/Cocoon/releases).
2. Unzip and move **Cocoon.app** into `/Applications`.
3. **First open:** right-click the app → **Open** → confirm.

macOS may warn that the app is from an unidentified developer. That’s expected for this ad-hoc signed build (not Apple notarized yet). After you open it once, it launches normally.

Optional alternative if Gatekeeper blocks you:

```bash
xattr -d com.apple.quarantine /Applications/Cocoon.app
```

### Requirements

- macOS 13 (Ventura) or later
- Bose headphones or earbuds paired and connected over Bluetooth

Cocoon finds your paired Bose device automatically. If several are paired, it prefers the one that’s currently connected.

---

## How to use

1. Click the headphones icon in the menu bar.
2. Pick **Noise Cancellation**, **Transparency**, or **Off**, or drag **Noise Level** for a custom blend.
3. Open **Settings…** for Spatial modes, EQ, preferences, device details, and About.
4. If control stops responding while music still plays, use **Settings → Preferences → Reconnect**, or disconnect/reconnect Bluetooth and try again.

Only one app can own the Bose control channel at a time. Quit Bose Music (or similar) if Cocoon can’t connect.

---

## Supported devices

| Device | Status |
|--------|--------|
| QuietComfort Ultra Headphones (2nd Gen) | Tested |
| QuietComfort Ultra Earbuds (2nd Gen) | Tested |
| QuietComfort Ultra Earbuds (1st Gen) | Should work* |

\*Same Bose messaging protocol. Reports from other Bose models (QC45, NC700, etc.) are welcome.

---

## Troubleshooting

**Stuck on “Connecting…”**  
Disconnect the headphones in **System Settings → Bluetooth**, reconnect them, then choose **Reconnect** in Settings → Preferences (or restart the app).

**Music plays, but modes don’t change**  
The audio link can stay up while the control channel drops. Reconnect Bluetooth, then tap **Reconnect** in Preferences.

**No battery in the menu bar**  
Open the menu once to refresh. Confirm “Show Battery” is on in Preferences. If it’s still blank, reconnect.

**Launch at Login doesn’t stick**  
Allow Cocoon under **System Settings → General → Login Items**. The toggle works when you run the bundled `Cocoon.app` (not a raw command-line binary).

---

## Acknowledgments

Thank you to **JimmyCalhoun** for **[ANChor](https://github.com/JimmyCalhoun/ANChor)**, the original menu-bar app, the first release pipeline, and the idea that Bose noise control belongs one click away on the Mac. Cocoon builds on that foundation.

Protocol research that made Bose messaging possible:

- **[bosectl](https://github.com/aaronsb/bosectl)** by Aaron Bockelie — BMAP documentation and reference implementation
- **[Bose-QuietComfort-Ultra-Protocol](https://github.com/docentYT/Bose-QuietComfort-Ultra-Protocol)** by docentYT
- **[quietdeck](https://github.com/m4rcelnoel/quietdeck)** — verified live audio / EQ behavior on QC Ultra 2 headphones

---

## Build from source

For contributors and local builds:

```bash
git clone https://github.com/mrlopezco/Cocoon.git
cd Cocoon
./scripts/rebuild-and-run.sh
```

That builds a release bundle, installs to `/Applications`, and opens the app. More detail: [docs/build-and-test.md](docs/build-and-test.md). Ideas under consideration: [docs/roadmap.md](docs/roadmap.md). Release history: [CHANGELOG.md](CHANGELOG.md).

---

## License

MIT — see [LICENSE](LICENSE).
