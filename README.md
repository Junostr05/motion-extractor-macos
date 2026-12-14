# Motion Extractor

A native macOS app that reveals hidden movement in video: everything that stands still disappears,
only the motion remains. Based on the techniques in
[Posy's "Motion Extraction"](https://martinoshelf.neocities.org/posy-motion-part1).

![Motion Extractor: a whole city street turns grey, only the moving car, cyclist and balloon remain](docs/screenshots/preview.png)

**Requirements:** a Mac with Apple Silicon (M1 or later) and **macOS 27**. Interface in English and German.

## Install

1. Download `MotionExtractor.dmg` from the [latest release](https://github.com/Junostr05/motion-extractor-macos/releases/latest).
2. Open it and drag **MotionExtractor** onto **Programme** (your Applications folder).
3. The app is ad-hoc signed, not notarized, so macOS blocks the first launch. Open
   **System Settings → Privacy & Security**, click **Open Anyway** next to the message about Motion Extractor,
   and confirm. You only do this once.

## First start

Before anything goes online, the app asks for:

- **FFmpeg.** If a usable FFmpeg is already installed (for example with Homebrew), the app uses it and downloads
  nothing. Otherwise it downloads a static Apple Silicon build from
  [ffmpeg.martin-riedl.de](https://ffmpeg.martin-riedl.de) (about 30 MB), verifies its SHA-256 checksum and code
  signature, and keeps it in `~/Library/Application Support/MotionExtractor`.
- **Updates.** *Check and tell me*, *check and install automatically*, or *don't check*. With "don't check",
  nothing goes online at startup; **Motion Extractor → Check for Updates…** still works.
- **Preview resolution.** 480p, 720p or 1080p for the live preview, with a recommendation for your Mac's chip.
  Exports are not affected. Everything can be changed later under **Settings** (bottom of the sidebar, or ⌘,).

Updates come from the GitHub releases of this project. FFmpeg is updated the way it was installed:
`brew upgrade` for Homebrew (which may update related packages too), or a fresh verified download for the app's
own copy.

## Before and after

Everything that stands still disappears; only what moved remains.

![Before and after comparison with the Neutral Grey effect](docs/screenshots/compare.png)

## Using it

On the first start you choose a language (English or German), then a short tour points at every control.
Skip it if you like; it stays available under **Help → Motion Extractor Tour**. The **?** next to Settings
turns on help mode: point at anything to have it explained. The **ⓘ** next to Effects shows what each effect does.

- **Open** a video (⌘O) or drop it onto the window.
- **Pick an effect** in the sidebar. Every effect shows a thumbnail of your video.
- **Tune** it in the inspector. Hover any control to learn what it does and when it matters.
- **Timeline:** click to choose the moment that is previewed, drag the ends to trim the export.
- **Effect / Original / Compare** (⌘1–3) switches between result, source and a before/after wipe.
- **Export** (⌘E) a video (H.264, HEVC, ProRes 422), a GIF or a still image.
- **Batch Export** (⌘B) applies the current look to many videos. Existing files are never overwritten.
- **Presets** save an effect with all its settings. **Undo** (⌘Z) works for every adjustment.

## Effects

| | Effect | What you see |
|---|---|---|
| <img src="MotionExtractor/Resources/Tour/tour-original.png" width="160" alt="Source frame"> | *Your video* | The unchanged picture |
| <img src="MotionExtractor/Resources/Tour/tour-grey.png" width="160" alt="Neutral Grey (Posy)"> | Neutral Grey (Posy) | Still areas turn grey, movement shows its direction |
| <img src="MotionExtractor/Resources/Tour/tour-black.png" width="160" alt="Difference"> | Difference | Movement lights up on black |
| <img src="MotionExtractor/Resources/Tour/tour-glow.png" width="160" alt="Glow"> | Glow | Movement glows on top of itself |
| <img src="MotionExtractor/Resources/Tour/tour-trails.png" width="160" alt="Light Trails"> | Light Trails | Bright objects leave long-exposure streaks |
| <img src="MotionExtractor/Resources/Tour/tour-decay.png" width="160" alt="Fading Trails"> | Fading Trails | Movement leaves comet tails |
| <img src="MotionExtractor/Resources/Tour/tour-heat.png" width="160" alt="Heatmap"> | Heatmap | Colour shows how much is moving |
| <img src="MotionExtractor/Resources/Tour/tour-edge.png" width="160" alt="Edges"> | Edges | Line drawing of outlines |
| <img src="MotionExtractor/Resources/Tour/tour-blend.png" width="160" alt="Custom Blend"> | Custom Blend | Any of 13 blend modes between two frames |

## Build from source

Needs Xcode 27 (for the Liquid Glass icon and the SwiftUI macros).

```bash
cd MotionExtractor
./build.sh      # → build/MotionExtractor.app
./make-dmg.sh   # → build/MotionExtractor.dmg
```

Tests (the render tests run when `MOTION_FFMPEG` points to an ffmpeg):

```bash
cd MotionExtractor
MOTION_FFMPEG=/opt/homebrew/bin/ffmpeg DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
```

The version number lives in `MotionExtractor/VERSION`. For notarized builds, see `notarize.sh`.

### Layout

```
MotionExtractor/
├── Resources/              AppIcon.icon (Icon Composer), English and German strings
├── Sources/MotionExtractor/
│   ├── App/                app, delegate, menu commands
│   ├── Core/               effects and their FFmpeg filter graphs, settings, export options
│   ├── Engine/             FFmpeg process, discovery and updates, app updates
│   ├── Model/              window state, export, batch, preferences
│   └── Views/              SwiftUI views
└── Tests/
```

All frame mixing happens inside FFmpeg (`tmix`, `blend`, `lagfun`), which streams frames with bounded memory.
The filter graphs are the same as in version 1.3; a test compares them character by character.
