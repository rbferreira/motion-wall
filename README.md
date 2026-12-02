<div align="center">

**English** · [Português](README.pt-BR.md) · [Español](README.es.md)

<img src="docs/icon.png" width="128" alt="Motion Wall icon">

# Motion Wall

**Any video as an animated wallpaper on the macOS lock screen.**

An anime scene, a music video, a clip of your own: it plays on the lock screen, slows down
smoothly when you unlock, and becomes your desktop wallpaper.

![macOS 15.4+](https://img.shields.io/badge/macOS-15.4%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/SwiftUI-blue)
![Languages](https://img.shields.io/badge/languages-EN%20%C2%B7%20ES%20%C2%B7%20PT--BR-purple)
![MIT License](https://img.shields.io/badge/license-MIT-green)

<img src="docs/screenshot.png" width="720" alt="Motion Wall with a video open">

</div>

---

## ✨ Features

- 🎬 **Any video**: mp4, mov, mkv, webm…, any resolution or length. It's cropped to fill the screen, with no black bars.
- 🔗 **Download straight from YouTube**: paste the link and you're done. It grabs the best available quality (up to 8K), video only.
- ✂️ **Pick the clip** on a filmstrip timeline, down to the exact frame.
- 🖼️ **Pick the wallpaper frame**: the video starts and ends on it, so the loop never jumps.
- 👀 **Preview** the result looping, exactly as it will look on the lock screen.
- 🐢 **Smooth slow-down** when you unlock, just like Apple's wallpapers: in-between frames are synthesized with motion interpolation.
- ↩️ **Restore original**: Apple's video is backed up and comes back with one click.
- 🌍 **English, Spanish and Brazilian Portuguese**, following your system language.

<div align="center">
<img src="docs/screenshot-empty.png" width="560" alt="Motion Wall start screen">
</div>

## 🚀 Install

Requires **macOS 15.4 or later** on **Apple Silicon**, plus [Homebrew](https://brew.sh) with
`ffmpeg` and `yt-dlp` (the app uses them to read, convert and download videos):

```sh
brew install ffmpeg yt-dlp
```

### Download

1. Download **`MotionWall-<version>.dmg`** from the [latest release](https://github.com/rbferreira/motion-wall/releases/latest).
2. Open it and drag **Motion Wall** to **Applications**.
3. The first time, macOS blocks the app because it isn't notarized by Apple. Open
   **System Settings › Privacy & Security**, scroll down and click **Open Anyway**
   (or run `xattr -dr com.apple.quarantine "/Applications/Motion Wall.app"`).

### Build from source

You'll also need the [Command Line Tools](https://developer.apple.com/xcode/resources/):

```sh
xcode-select --install          # if you don't have them yet

git clone https://github.com/rbferreira/motion-wall.git
cd motion-wall
./scripts/build-app.sh          # builds build/MotionWall.app
open build/MotionWall.app
```

Want it in Applications? `cp -R build/MotionWall.app /Applications/`

## 🎮 Usage

1. In **System Settings › Wallpaper**, pick one of Apple's animated wallpapers (e.g. *Tahoe Day*) and wait for it to download. That's the one that will play your video.
2. Open **Motion Wall**. Drop a video, click **Open…** or paste a YouTube link.
3. On the timeline, drag the **yellow edges** to pick the clip and the **white marker** to pick the frame that stays on the desktop. The ◀ ▶ arrows step one frame at a time.
4. Click **Preview** to check it first, if you like.
5. Click **Apply to Lock Screen**, then **Lock Screen to See It** (or ⌃⌘Q).

To undo: **Restore Original**.

## 🔬 How it works

Since Sonoma, Apple's animated wallpapers ("Aerials") are `.mov` files in
`~/Library/Application Support/com.apple.wallpaper/aerials/videos/<ID>.mov`. Motion Wall
converts your video to the same format and puts it in place of one of them. The original goes to
`~/Library/Application Support/MotionWall/backup/`.

The hard part is getting macOS to accept the video. This is what the `WallpaperAerialsExtension` logs show:

| What macOS does | What it means for us |
|---|---|
| The still wallpaper is the **frame at time zero** (`Generating image of video at time 'zero'`) | the generated video **starts** on the chosen frame |
| On the lock screen the video plays and **loops on its own** when it ends | it also **ends** on that frame, so the loop doesn't jump |
| On unlock it **slows down** by decoding more temporal layers (`RAMP-DOWN switch from level 1 to level 2…`) | the HEVC stream needs **temporal sub-layers** (TSA frames), like iPhone slow-motion |
| Without those layers reading fails (`VideoSampleReadingErrors Code=4`) | the wallpaper went **black** on unlock |
| In slow motion, repeated frames show up as **stutter** | the 240 fps must be **different** frames, synthesized by interpolation |

So the conversion has three steps:

```
your video ──► ffmpeg ──► ffmpeg ─────────────────► VideoToolbox ──────────────► aerial .mov
              builds     4K 16:9, drops duplicate   interpolates to 240 fps     HEVC Main10, 240 fps,
              the clip   frames, marks scene cuts   (VTFrameRateConversion)     5 temporal layers
                                                    + layered HEVC encoder      (same as Apple's)
```

1. **Clip**: `[wallpaper → end] + fade + [start → wallpaper]`, so the video starts and ends on the same frame.
2. **Scale**: 3840×2160, filling the screen. `mpdecimate` drops duplicate frames (common in anime) and scene detection marks the cuts, where the app doesn't interpolate.
3. **Encode** (`TemporalEncoder.swift`): Apple's `VTFrameRateConversion` synthesizes the in-between frames up to 240 fps, and `VTCompressionSession` writes HEVC Main10 with a 15 fps base layer (240/15 = 2⁴ → 5 temporal layers).

## 🌍 Localization

The app follows your system language: **English** (default), **Español** and **Português (Brasil)**.
To use a different language just for Motion Wall: System Settings › General › Language & Region › Applications.

Strings are written in English in the code and translated in
`Resources/Localization/<lang>.lproj/Localizable.strings`. To add a language, copy `en.lproj`,
translate the values and run `./scripts/check-localization.py`, which checks that every string
in the code is translated and that the format specifiers match.

## 🗂️ Project layout

```
Sources/MotionWall/
├── MotionWallApp.swift       app and window
├── ContentView.swift         UI
├── Theme.swift               colors and button styles
├── WindowConfigurator.swift  unified title bar
├── AppModel.swift            UI state
├── VideoConverter.swift      ffmpeg: probing, clip assembly, preview, filmstrip
├── TemporalEncoder.swift     VideoToolbox: interpolation + layered HEVC
├── AerialStore.swift         reads, swaps and restores the aerial videos
├── YouTubeDownloader.swift   downloads via yt-dlp
├── PreviewPlayer.swift       looping preview player
└── LockScreen.swift          "lock screen" button
Resources/
├── AppIcon.icns
└── Localization/             en, es, pt-BR
scripts/
├── build-app.sh              builds the .app
├── release.sh                builds the release .dmg (version in VERSION)
├── make-icon.sh              generates the icon (drawn in SwiftUI)
├── snapshot.sh               renders the window to a PNG, in any language
├── check-localization.py     checks the translations
└── demo-video.sh             generates a royalty-free demo video
```

## ⚠️ Limitations

- **On unlock the video stops wherever the slow-down ends**, just like Apple's own videos. The chosen frame comes back when the wallpaper reloads (after a restart, for example).
- **Only an aerial that's already downloaded** in System Settings › Wallpaper can be replaced, and it has to be selected there.
- **macOS updates** may download the original video again. If that happens, just apply it again.
- **HDR videos** aren't converted. The in-app download already prefers the SDR version.

## ⚖️ Disclaimer

Motion Wall is unofficial and not affiliated with Apple. It modifies wallpaper files in your
`~/Library` folder, always keeping a backup of the original. Downloading YouTube videos may violate
YouTube's Terms of Service. Use it with content you have the right to use, for personal use.

## 📄 License

[MIT](LICENSE) © 2026 Rafael Ferreira
