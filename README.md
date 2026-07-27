# Motion Extractor (macOS, Apple Silicon)

A native **SwiftUI** desktop app that reveals hidden movement in video using the
motion-extraction techniques from
[Posy's "Motion Extraction" article](https://martinoshelf.neocities.org/posy-motion-part1).

All heavy lifting is delegated to **FFmpeg** running as an asynchronous subprocess. As the
article notes, doing this with in-memory frame loops (e.g. `cv2.VideoCapture`) accumulates
RAM badly; FFmpeg streams frames and performs temporal mixing (`tmix` / `tblend`) with bounded
memory. The app is a thin native GUI that builds the correct `filter_complex` string and runs
`ffmpeg`, streaming progress back to the UI.

- Native **arm64** (Apple Silicon, M1/M2/M3/M4), macOS **15 (Sequoia)**.
- Builds into a **standalone `.app`** with a **self-contained ffmpeg/ffprobe** bundled inside —
  no Homebrew required on the target machine.
- No Xcode project required — builds with the Swift toolchain + a shell script.

---

## 1. Prerequisites (build machine)

You need the Swift toolchain and (for the default bundling strategy) a local FFmpeg to copy from.

```bash
# Swift / command-line developer tools (skip if `swift --version` already works)
xcode-select --install

# FFmpeg — used as the source for the bundled, relocated binary
brew install ffmpeg
```

> The build copies your Homebrew **arm64** `ffmpeg`/`ffprobe` into the app and rewrites their
> dynamic-library references so the result is fully self-contained (it no longer needs Homebrew).
> The **target** machine that runs the finished `.app` does **not** need FFmpeg or Homebrew.

---

## 2. Build the app

```bash
cd MotionExtractor
./build.sh
```

This will:

1. `swift build -c release` — compile the native arm64 binary.
2. Assemble `build/MotionExtractor.app` with a proper `Info.plist`.
3. Copy `ffmpeg` + `ffprobe` into `Contents/Resources`, recursively relocating their
   `/opt/homebrew` dylibs into `Contents/Resources/lib` (→ standalone bundle).
4. Ad-hoc code-sign everything inside-out (required: Apple Silicon SIGKILLs arm64 binaries
   with an invalid signature).

When it finishes you'll have **`MotionExtractor/build/MotionExtractor.app`**.

### FFmpeg bundling strategies (optional)

`build.sh` honors `FFMPEG_SOURCE`:

| Value | Behavior |
|---|---|
| `auto` (default) | Use `vendor/` if present, else `relocate`. |
| `relocate` | Copy Homebrew ffmpeg and relocate its dylibs → portable, native arm64, no network. |
| `vendor` | Use a static `ffmpeg`/`ffprobe` you placed in `MotionExtractor/vendor/`. |
| `download` | `curl` a static arm64 build. Set `FFMPEG_URL` and `FFPROBE_URL` (e.g. zips from osxexperts.net). |
| `system` | Copy Homebrew ffmpeg **as-is** — runs locally but is **not** portable. |

Example using your own static build:

```bash
mkdir -p vendor && cp /path/to/static/{ffmpeg,ffprobe} vendor/
FFMPEG_SOURCE=vendor ./build.sh
```

---

## 3. Run

```bash
open "build/MotionExtractor.app"
```

(or double-click it in Finder). Because it's ad-hoc signed (not notarized), the first launch
on **another** Mac may show a Gatekeeper warning. Either right-click → **Open**, or clear the
quarantine attribute:

```bash
xattr -dr com.apple.quarantine "build/MotionExtractor.app"
```

---

## 4. Using the app

The window is a two-pane layout: a **controls sidebar** on the left, an always-visible
**preview canvas** on the right, and a persistent **action bar** along the bottom.

1. **Load a video** — **drag it onto the window** or use *Choose…* in the sidebar. The clip is
   probed (trim range + default output name auto-fill) and an effect **thumbnail gallery** renders
   a tiny preview of each effect on a frame from your clip.
2. **Pick an effect** by clicking a tile in the gallery; contextual controls appear below
   (effect strength, glow blur, trail decay, palette, edge mode, or blend mode — depending on the
   effect).
3. **Frame shift** — `1`–`59` frames. `1` = adjacent frames; larger = longer motion trails. (This
   is the *literal* shift; the FFmpeg `tmix` window is `frames = shift + 1`, so a shift of `2`
   produces the article's `frames=3` example.)
4. **Output** — choose an Encoder (Software H.264, Hardware H.264/HEVC, or ProRes) and a Quality
   preset; optionally set a **Trim range**. Expand **FFmpeg command** to see/copy the exact command.
5. **Live preview** — with **Auto-preview** on (bottom-left toggle), the preview canvas
   automatically re-renders a short, low-res, looping clip ~0.7 s after any setting change, so you
   see the look update without pressing anything. **Quick Preview** renders a longer 5 s clip on
   demand.
6. **Process Video** renders the full clip at full resolution with a progress bar + **ETA**;
   **Cancel** stops it, **Reveal** opens the result in Finder. Settings persist between launches.

### More

- **Presets** — in the Effect section, *Save…* the current effect + parameters under a name, and
  recall or delete them from the **Presets** menu.
- **Preview scrubber** — the slider under the preview canvas chooses *which moment* of the clip the
  live preview and effect thumbnails render from.
- **Audio** — in the Output section: re-encode to AAC, copy the original track, or drop audio.
- **Batch** — *Batch…* (⌘B, or the action-bar button) opens a queue: add several videos, pick an
  output folder, and render them all with the current settings.
- **Stabilize input** — an Output toggle that runs ffmpeg's `deshake` on the source before the
  effect (great for handheld footage, especially with trails).
- **Before/after compare** — the split-rectangle button on the preview toggles a draggable wipe
  between the original frame and the processed frame at the scrubber position.
- **Fit / Fill & drag-out** — toggle how the preview fills the canvas; drag the "Drag out" chip to
  save the current result to Finder or another app.
- **Export** — Process ▸ Export Frame (⌘E) saves the current processed frame as PNG; Export GIF
  (⇧⌘E) saves a short (≤6 s) animated GIF.
- **Collapsible sections** — each sidebar section folds away (state remembered) so the controls fit
  smaller windows.
- **Advanced tuners** (sidebar ▸ Advanced) — fine composition control: motion gain, noise floor,
  gamma/contrast/saturation, tint, source denoise, edge thresholds, palette invert, background
  ghost, deshake strength. Every control defaults to a no-op.
- **Settings window (⌘, or the gear icon)** — Preview quality/length/delay, Encoding output
  resolution + frame rate, composition reset, and reset-all.
- **Keyboard / menus** — File ▸ Open (⌘O), Batch (⌘B), Clear Input (⌘⌫); Process ▸ Process Video
  (⌘R), HQ Quick Preview (⌘P), Export Frame (⌘E), Export GIF (⇧⌘E).

---

## 4a. Distribution

- **App icon** is generated by `Tools/make-icon.swift` and bundled automatically by `build.sh`
  (delete `Resources/AppIcon.icns` to regenerate, or replace it with your own).
- **DMG installer** — `./make-dmg.sh` builds `build/MotionExtractor.dmg` with a drag-to-Applications
  shortcut.
- **Notarization (for sharing to other Macs)** — the bundle is ad-hoc signed, which is fine locally
  but triggers a Gatekeeper warning elsewhere. To distribute cleanly, run `./notarize.sh` with your
  **Apple Developer ID** credentials (`DEV_ID_APP`, `APPLE_ID`, `TEAM_ID`, `APP_PASSWORD` env vars),
  then `./make-dmg.sh`. Without notarization, recipients can right-click → **Open**, or you can strip
  quarantine with `xattr -dr com.apple.quarantine MotionExtractor.app`.

### The effects → FFmpeg filtergraphs

`N` = Frame Shift Amount. Weight arrays are generated dynamically from `N`.

| Effect | What it does | Filter (flag) |
|---|---|---|
| **Raw Black Subtraction** | Absolute difference of frames N−1 apart → movement over black. | `-filter_complex` `format=gbrp,split[v1][v2];[v2]tmix=frames=N:weights=1 0…0[d];[v1][d]blend=all_mode=difference,format=yuv420p[out]` |
| **Neutral Grey (Posy)** | Static pixels → neutral grey; movement reveals direction. | `-filter_complex` `format=gbrp,split[v1][v2];[v1]tmix=frames=N:weights=-1 0…0 1:scale=2[ov1];[v2][ov1]blend=all_mode=multiply128,format=yuv420p[out]` |
| **Glowing Motion** | Motion extracted, Gaussian-blurred, added back → glowing trail. | `-filter_complex` `format=gbrp,split[v1][v2];[v1]tmix=frames=N:weights=-1 0…0 1:scale=2[ov1];[ov1]gblur=steps=6:sigma=5[ov2];[v2][ov2]blend=all_mode=addition,format=yuv420p[out]` |
| **Long-Exposure Light Trails** | Bright moving objects leave persistent streaks. *Decay slider.* | `-vf` `format=gbrp,lagfun=decay=D,format=yuv420p` |
| **Decay Motion Trails** | Motion mask with fading comet trails. *Decay slider.* | `…blend=all_mode=difference[m];[m]lagfun=decay=D,format=yuv420p[out]` |
| **Motion Heatmap** | Motion intensity → false color. *Palette: turbo/viridis/magma/…* | `…blend=all_mode=difference,format=gray,pseudocolor=preset=P,format=yuv420p[out]` |
| **Edge Detection** | Line-art / sketch of structure (not motion). *Mode: colormix/wires/canny.* | `-vf` `format=gbrp,edgedetect=mode=M,format=yuv420p` |
| **Custom Blend** | Frame difference through any `blend` mode. *Mode dropdown (~12).* | `…[v1][d]blend=all_mode=MODE,format=yuv420p[out]` |

**Weight generation** (`Sources/MotionExtractor/EffectMode.swift`):

- *core* = `"-1"` + (N−2) zeros + `"1"` → **N=3 → `-1 0 1`**, **N=5 → `-1 0 0 0 1`**
  (matches the article's example strings exactly).
- *delay* (raw subtraction) = `"1"` + (N−1) zeros → selects the oldest frame in the `tmix`
  window (an N−1 frame delay), then `blend=difference` gives the absolute difference.

> Note: the article's prose says "(N−1) zeros", but both of its worked example strings
> (`-1 0 1` for N=3, `-1 0 0 0 1` for N=5) use **N−2** zeros with `frames=N`. The app follows
> the concrete example strings so N=3 / N=5 reproduce the document verbatim.

### Encoders (`Sources/MotionExtractor/Encoder.swift`)

The motion-extraction filters create new pixels, so the video is always **re-encoded**;
**resolution and frame rate are always preserved**. Choose how it's encoded:

| Encoder | FFmpeg | Notes |
|---|---|---|
| **H.264 (Software)** | `libx264 -preset … -crf …` | Most compatible; honors CRF presets incl. Lossless. |
| **H.264 (Hardware)** | `h264_videotoolbox -q:v …` | Apple Silicon hardware — faster, smaller files. |
| **HEVC (Hardware)** | `hevc_videotoolbox -q:v … -tag:v hvc1` | Hardware H.265 — smallest files, Apple-friendly. |
| **ProRes 422** | `prores_videotoolbox -profile:v 3` | Editing intermediate; large files (quality preset ignored). |

### Output quality presets (`Sources/MotionExtractor/Quality.swift`)

The quality preset maps to a CRF (software) or a VideoToolbox `-q:v` value (hardware):

| Preset | Software (CRF) | Hardware (`-q:v`) | Notes |
|---|---|---|---|
| **High Quality** | `-preset slow -crf 16` | `70` | Visually near-lossless, larger files. |
| **Standard** (default) | `-preset medium -crf 18` | `58` | High quality, balanced size. |
| **Smaller File** | `-preset medium -crf 23` | `45` | Smaller files, slightly softer. |
| **Lossless** | `-preset medium -crf 0` | `100`* | *Software is truly lossless; hardware is near-lossless. |

Audio is re-encoded to AAC if present.

---

## 5. Project layout

```
MotionExtractor/
├── Package.swift                       # SwiftPM executable target, .macOS(.v15)
├── Info.plist.in                       # bundle metadata template
├── build.sh                            # compile → assemble .app → bundle ffmpeg → sign
├── make-dmg.sh                         # package .app into a distributable DMG
├── notarize.sh                         # Developer-ID sign + notarize + staple (needs your account)
├── Tools/make-icon.swift               # generates AppIcon.icns (AppKit, no deps)
├── vendor/                             # (optional) drop static ffmpeg/ffprobe here
└── Sources/MotionExtractor/
    ├── MotionExtractorApp.swift        # @main App / window
    ├── ContentView.swift               # top-level split layout (sidebar | preview) + drop
    ├── SidebarView.swift               # controls column (files, gallery, params, trim, command)
    ├── EffectGalleryView.swift         # visual effect-thumbnail picker
    ├── PreviewCanvasView.swift         # always-on preview + looping AVPlayerView
    ├── ActionBar.swift                 # auto-preview toggle, progress/ETA, actions
    ├── ThumbnailGenerator.swift        # per-effect low-res frame renderer
    ├── BatchProcessor.swift            # sequential multi-file queue
    ├── BatchView.swift                 # batch sheet UI
    ├── Preset.swift                    # saved effect+params model
    ├── EffectParams.swift              # palette / edge / blend enums
    ├── ProcessingViewModel.swift       # state + orchestration (@MainActor)
    ├── EffectMode.swift                # effect enum, EffectOptions, filter-string generation
    ├── Quality.swift                   # quality presets (CRF + VideoToolbox -q:v)
    ├── Encoder.swift                   # software/hardware/ProRes encoder args
    ├── FFmpegRunner.swift              # async Process wrapper, -progress parsing, trim, cancel
    ├── VideoProbe.swift                # ffprobe → frame count for the progress bar
    └── FFmpegLocator.swift             # bundled → Homebrew → PATH resolution
```

---

## 6. Troubleshooting

- **"ffmpeg killed / app won't process"** — almost always a code-signing issue after editing
  binaries. Re-run `./build.sh`; it signs inside-out. Verify with
  `codesign --verify --verbose build/MotionExtractor.app`.
- **Bundle not portable** — run `otool -L build/MotionExtractor.app/Contents/Resources/ffmpeg`;
  it should show **no** `/opt/homebrew` paths. If it does, you used `FFMPEG_SOURCE=system`.
- **Gatekeeper "damaged"** on another Mac — `xattr -dr com.apple.quarantine` the `.app`
  (see §3). For public distribution you'd notarize with an Apple Developer ID (out of scope here).
