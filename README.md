# Stem Studio — GarageBand Stem Exporter

Native macOS SwiftUI app and AppleScript automation engine that batch-exports cycle-aligned WAV stems from GarageBand, including **automatic Smart Controls drum kit piece isolation** (`Kick`, `Snare`, `Toms`, `Hi-Hat`, `Cymbals`, `Percussion`).

GarageBand does not include a built-in "Export All Tracks as Audio Files" command. Stem Studio wraps a hardened AppleScript automation backend inside a lightweight native macOS desktop interface so every track bounces cleanly at bar `1.1.1` for import into Ableton Live, Logic Pro, FL Studio, or Pro Tools.

## Features

- **Native macOS Desktop UI:** Compact pastel rose-and-lavender SwiftUI window (`Stem Studio.app`) with output folder picker, automatic track count detection, drum-split toggle, and live bounce progress.
- **Cycle-Aligned WAV Exports:** Automatically enables **Export cycle area** and uncompressed **WAV** output so every stem stays sample-aligned.
- **Smart Controls Drum Piece Isolation:** Detects GarageBand drum tracks and bounces each active kit piece (`Kick`, `Snare`, `Toms`, `Hi-Hat`, `Cymbals`, `Percussion`) separately via verified `AXPress` + coordinate/slider fallbacks, then restores your kit state.
- **Global & Local Cancellation with Rollback:** Press `⌃⌥⌘.` from anywhere (or `⌘.` / `Esc` inside Stem Studio) to stop cleanly—active drum switches and Solo states are automatically restored.
- **Zero External Dependencies:** Compiles directly with macOS Xcode Command Line Tools (`swiftc`) and built-in `osascript`.

## Requirements

- macOS 13+ (tested on Apple Silicon)
- GarageBand for macOS
- Xcode Command Line Tools (`xcode-select --install`)

## Build & Install

~~~bash
git clone https://github.com/andreh55/garageband-stem-exporter.git
cd garageband-stem-exporter
./build.sh
~~~

This compiles `StemExporterApp.swift`, bundles `stem_exporter.applescript` and `AppIcon.icns`, and installs `/Applications/Stem Studio.app`.

### First-Launch Permissions

1. Open **System Settings > Privacy & Security > Accessibility** and enable **Stem Studio.app**.
2. On first run, approve macOS Automation prompts allowing **Stem Studio** to control **GarageBand** and **System Events**.

## Usage

1. Open your project in **GarageBand**.
2. Select **Track 1** (top track), clear any active Solo/Mute buttons, close **Library (`Y`)**, and set the yellow **Cycle bar (`C`)** across your song range.
3. Open **Stem Studio**, pick an output folder, click **Detect** (or set the track count manually), and click **Export Stems**.
4. Leave keyboard and mouse focus alone while stems bounce; press **`⌃⌥⌘.`** anytime to cancel safely.

## Repository Structure

- `StemExporterApp.swift` — Native SwiftUI frontend, progress parser, and global cancel hotkey handler
- `stem_exporter.applescript` — GarageBand UI automation engine (standalone and CLI modes)
- `build.sh` — One-command `.app` bundler and `.icns` icon generator
- `icon.png` / `AppIcon.icns` — Embedded application icon assets

## License

MIT License — see [LICENSE](LICENSE) for details.
