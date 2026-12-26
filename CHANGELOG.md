# Changelog

All notable changes to MacFrameGen are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.3.0] - 2026-12-26

### Fixed

- Colours on Display P3 screens (recent MacBooks, iMac, Studio Display): the output window is now
  tagged sRGB, the colour space of console video, so the picture no longer looks oversaturated.
- MacFrameGen no longer selects a webcam by itself when no capture card is connected. It only selects
  the card you chose before or a device named like a capture card; otherwise you choose one under
  **Device**.

### Changed

- The capture card you choose is remembered. (Previously a virtual camera such as OBS's could
  be picked at every launch.)

### Added

- Output to OBS through Syphon: turn on **Send to OBS via Syphon** and add a **Syphon Client** source
  (server "MacFrameGen") instead of a window capture. Each frame is handed to OBS at its display time,
  so recordings have far fewer repeated frames (2.6 % against about 10 %) and the card's colours.
  The readout and `--log` show the frame rate sent to OBS.
- `scripts/fetch-syphon.sh` builds Syphon.framework from source at a pinned commit; `build.sh` embeds
  it when present and builds without the Syphon output otherwise.

## [0.2.0] - 2026-11-25

### Added

- The Mac and its display stay awake while MacFrameGen is running, so the screen doesn't dim or
  sleep while you play with a controller.

## [0.1.0] - 2026-11-24

First release.

### Added

- Real-time frame generation for UVC capture cards (tested with an Elgato Game Capture Neo and a PS5):
  30 → 60 fps (2×) or 30 → 120 fps on a 120 Hz screen (4×).
- Two frame generators: a fast Metal shader (about 4 ms per 1080p frame, the default) and Apple's
  VideoToolbox low-latency interpolator (about 14 ms).
- Repeated-frame detection that works with console HDR on and off.
- Extra in-between frames when the game dips below its target frame rate (shader only).
- Low-latency scheduling and a dedicated presenter thread: about 40 ms capture → screen in full screen.
- On-screen readout (⌘F): game fps → output fps, latency, and the game's estimated render resolution.
- Console HDR fix for the dark picture the card produces when the console outputs HDR, with a strength slider.
- Recordable output window, and sharing the card with OBS.
- Game window mode for games running on the Mac.

[Unreleased]: https://github.com/PabloVSouza/MacFrameGen/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/PabloVSouza/MacFrameGen/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/PabloVSouza/MacFrameGen/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/PabloVSouza/MacFrameGen/releases/tag/v0.1.0
