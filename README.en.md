# PhotoStudio

[简体中文](README.md) | **English**

A native macOS camera photo browser with a folder tree, full RAW decoding, and Liquid Glass UI. Built with SwiftUI, AppKit, ImageIO, Core Image, and bundled LibRaw 0.22.3, PhotoStudio browses photos in their original folders without importing them into a library.

Published version: **1.6.0 (build 25)** · Minimum OS: **macOS 26.0** · Validated architecture: **Apple Silicon**. The application currently uses a primarily Chinese interface; this repository provides Chinese and English documentation.

## New in 1.6.0

- When enabled, auto-advance waits for both a star rating and a pick or reject flag, in either order. You can also choose to advance after either action, only after setting a rating, or only after setting a flag. Auto-advance skips companions synced by the edit. Manual navigation still visits each visible file.
- Press F to inspect focus at actual size. Local Vision detection cycles through eyes and faces, falling back to the image center. Press ⌘0 to fit again.
- Press J to highlight clipped channels in red and deep shadows in blue. These are sampled from the rendered sRGB image, so they cannot establish sensor clipping.
- Press G to compare four images. Preselect four or expand an existing pair. D cycles the active pane, S swaps the current row and arrow keys skip the other displayed images. Drag to replace, or lock a pane to keep it in place.
- Settings lets you turn synchronized zoom and pan on or off separately for two and four photos. Both default to on. Turn sync off to inspect each image independently. Turning it back on aligns the other images with the active pane.
- Four-photo comparison reuses full-resolution image layers. During a pinch, scroll or drag, the other panes follow at display refresh intervals and align at the end of the gesture.

### Review and shortcuts

- Enable auto-advance or paired RAW grouping under Settings. Both default to off. With RAW visible, click a format badge to expand a group.
- Click the footer progress count to filter the folder by picks, rejects, ratings only or unreviewed. Collapsed groups count once, by cover.
- Press ⌘/ to customize common shortcuts, check conflicts or reset assignments. This guide lists the defaults.

## New in 1.4.1

- In Settings, control rating and flag sync from ordinary photos (JPEG, HEIC and others) to RAW and from RAW to ordinary photos independently. Both defaults are on. Each edit or clear affects only that field on matching files of the other type in the same folder, including hidden photos.
- Use the export button or ⌘E to copy selected originals, the current list, picks or photos matching an exact, minimum or maximum star rating. Unrated images are excluded by default. Check counts and total bytes before exporting. Existing files are skipped.
- EXIF and histogram panels float in the upper right, just inside the navigation arrow. Toggling them keeps the photo and arrows in place. Larger toolbar buttons have more space and wrap in narrow windows.
- Click a photo or press `[` or `]` to activate the left or right pane. Drag filmstrip thumbnails into either pane, or Option-click for left and Shift-click for right. Press S to swap. Lock a pane to prevent replacement.
- Preview arrows appear on hover. Press ⌘/ or use Settings or Help to search keyboard shortcuts and gestures.
- Click the diagonal arrows to the right of 100% to enter immersive mode. Press Tab to exit. Each photo shows its filename at the bottom, including both photos in comparison view.

## New in 1.4.0

- Combine rating, flag, format and analysis filters. Changing a filter clears multi-selection.
- Command-click to toggle, Shift-click to extend, ⌘A to select the current list and ⇧⌘A to return to one photo. Apply ratings or flags in bulk. The selection menu copies or moves selected originals without overwriting existing files. Batch trash includes only listed files. ⌘Z restores the last trash operation in this window. Folder moves cannot be undone.
- Press C to compare photos. Zoom and pan are synchronized by default. The arrow keys change the active photo. I toggles the EXIF panel alongside the histogram (H).
- Start local analysis with the sparkles button. Vision compares the 32 most recently active groups in file order. Aesthetics and local edge sharpness inform suggestions. Review individual groups, suggested picks and possible blur. Photos stay local and suggestions never modify files or manual ratings.

Analysis uses thumbnails up to 512 pixels across, honors Include RAW and ignores other filters. Each visible format is evaluated independently. Results are held in memory until the folder or RAW scope changes, or a rescan finds changes. Distant matches can be missed. Use Space to verify sharpness at actual size, especially with haze, noise or shallow depth of field.

## Updates and shortcuts

To upgrade from 1.2.7 or earlier, replace the application manually once. From 1.3.0, use PhotoStudio → Check for Updates or Settings → Software Update to review, download, install and relaunch. Manual checks query public GitHub releases without login. See [Publishing updates](Docs/Development.en.md#in-app-updates) for required signed assets.

- Tab hides or restores the panels. Hold Space on the focused canvas to inspect the pointer area at 100%. Release to restore the view.
- Use 1–5 to rate, 0 to clear stars, P to pick, X to reject and U to clear the flag. These marks appear on thumbnails and stay local to the path, modification date and file size. They leave originals untouched.
- H toggles RGB and luma histograms. Clipping estimates count sampled display pixels with any sRGB channel at 255. They cannot establish sensor clipping.
- Change the canvas background in View or Settings. Adjust thumbnail size from the footer, overview or Settings.
- The Trash dialog shows a thumbnail, file count and total size. A primary failure stops companion removal. ⌘Z restores the last Trash operation in this window without overwriting existing files.

## Features

- **Folder browsing:** add multiple folders, expand subfolders on demand, and browse each directory independently. RAW visibility, expansion, and the last browsing location persist across launches.
- **Photo preview:** fit to window, actual pixels at 100%, pinch to zoom, and drag to pan. Portrait and landscape photos stay centered in previews and thumbnails.
- **Quick selection:** a bottom filmstrip and expandable thumbnail overview, with preview arrows, keyboard navigation, and one photo per trackpad swipe with momentum filtering.
- **RAW support:** Apple RAW decoding with bundled LibRaw fallback, camera and exposure metadata, and a compatibility view that distinguishes tested files from declared support.
- **Move to Trash:** an in-window confirmation offers to include RAW files with the same filename stem in the same directory and remembers the choice.
- **Native interface:** Liquid Glass, system windows, and a native sidebar. Opening and closing the overview preserves preview zoom and pan and respects Reduce Motion.

## Requirements

| Component | Requirement |
| --- | --- |
| Operating system | macOS 26.0 or later |
| Developer tools | Full Xcode 26 or later, including the macOS 26 SDK or newer |
| Build tools | Swift, Clang, SwiftPM, and system signing tools supplied with Xcode |
| Optional validation | Python 3.9+ for downloading and validating public RAW samples |
| Validated environment | Apple Silicon running macOS 27.3; macOS 26 hardware and Intel have not been validated |

## Download and install

Download the DMG or ZIP from [GitHub Release v1.6.0](https://github.com/ZedXiao/PhotoStudio/releases/tag/v1.6.0), for **macOS 26.0+ and Apple Silicon (arm64)**. Open the DMG and drag PhotoStudio to Applications, or extract the ZIP and copy the app. Xcode is not required to run it. The release also includes SHA-256 checksums.

**Signing and notarization: this version is ad hoc signed. It is not Apple Developer ID signed and has not been notarized by Apple.**

## Build from source

```sh
git clone https://github.com/ZedXiao/PhotoStudio.git
cd PhotoStudio
./script/build_and_run.sh
```

The script builds and launches `dist/PhotoStudio.app`. You can open the bundle in Finder or copy it to Applications. Scripts prefer `/Applications/Xcode.app`; set `DEVELOPER_DIR` for another Xcode location as described in the [development guide](Docs/Development.en.md).

LibRaw source is included. Normal builds and photo browsing require no third-party dependency or test-photo downloads. Caches stay in `.build/`; generated applications and downloaded fixtures are excluded from Git. The script creates an ad hoc signed development application; it does not perform Developer ID signing or notarization.

```sh
./script/build_and_run.sh --build-only  # Build the .app only
./script/build_and_run.sh --verify      # Build, launch, and check the process
./script/package.sh                    # Release build, DMG, ZIP, and SHA-256 checksums
./script/test.sh                       # Core tests; no RAW sample downloads required
```

Locally built packages are saved in `dist/` and use the same ad hoc signing approach as the release above.

## Using PhotoStudio

1. Choose “添加文件夹…” (Add Folder) or “打开照片…” (Open Photo), or drag files or folders into the window.
2. Expand the sidebar tree and select a directory. A parent directory does not combine its descendants' photos. RAW files are hidden by default; opening a RAW file directly enables RAW visibility for its directory.
3. Select a thumbnail. Double-click the main image to switch between fit to window and 100%. When zoomed in, drag or scroll with the trackpad to pan.
4. Click the up arrow on the filmstrip's top edge to open the overview. Single-click to select, double-click to open, or use the down arrow or Esc to close it. The large panel slides down to reveal the stationary filmstrip.
5. Choose “移到废纸篓…” (Move to Trash). Including companion RAW files is initially off, then remembers only your last confirmed choice across launches. Hidden RAW files can be matched. Deleting a RAW file directly affects only that file; failures are reported per file.

The sidebar's remove button and “从列表中移除” (Remove from List) remove the saved folder entry while keeping files on disk. A moved folder or offline volume can be retried or located again.

## Keyboard shortcuts and gestures

| Action | Shortcut / gesture |
| --- | --- |
| Open photo | `⌘O` |
| Add folder | `⇧⌘O` |
| Previous / next photo | `←` / `→`, or floating preview arrows |
| Trackpad navigation | Swipe horizontally while fitted; at most one photo per gesture |
| Zoom in / out | `⌘=` / `⌘-`, or pinch on the trackpad |
| Fit / actual pixels | `⌘0` / `⌘1`, or double-click the main image to toggle |
| Refresh folder | `⌘R` |
| Toggle RAW visibility | `⇧⌘R` |
| Toggle filmstrip | `⌥⌘T` |
| Move to Trash | `⌘⌫` |
| Close overview / cancel deletion | `Esc` |

## RAW compatibility and performance

A labeled temporary preview can appear while RAW decoding runs. Pixel inspection uses the fully decoded image. PhotoStudio tries Apple Core Image first and statically compiled LibRaw 0.22.3 next. Thumbnails may use embedded previews. Actual support depends on the camera, compression mode, and operating system; recognizing a file extension does not guarantee decoding.

The existing validation record covers **18 CC0 original samples**: all passed automatic decoding, and 16 passed forced LibRaw decoding. Two Nikon Z 8 high-efficiency NEF samples require system decoding. Results apply to the specific files and system in the [RAW validation report](Docs/RAW-Validation.en.md). The Help menu's compatibility view separates tested samples, declared camera support, and failures in the current session.

Full decoding runs serially, prioritizes the selected photo, reuses a single directional prefetch, and cancels stale requests. The full-image cache budget is the smaller of one eighth of physical memory and 512 MiB. Thumbnails use separate queues, a memory cache and a local disk cache trimmed periodically to a 512 MiB target.

## Development and documentation

| Topic | 中文 | English |
| --- | --- | --- |
| Build, architecture, debugging, tests, and contributions | [开发指南](Docs/Development.zh-CN.md) | [Development guide](Docs/Development.en.md) |
| Version history | [更新日志](Docs/CHANGELOG.md) | [Changelog](Docs/CHANGELOG.en.md) |
| Camera samples and scope | [RAW 验证](Docs/RAW-Validation.md) | [RAW validation](Docs/RAW-Validation.en.md) |
| All documentation and historical verification | [文档索引](Docs/README.md) | [Documentation index](Docs/README.md) |
| Dependencies, source, and licenses | [第三方声明 / Third-party notices](Docs/Third-Party-Notices.md) | [Dependency provenance](Vendor/README.md) |

The SwiftPM package provides the `PhotoStudio` application and the `PhotoStudioProbe` validation tool. Its tests cover comparison, scanning, pairing, deletion, selection, EXIF orientation, preferences, trackpad events, and a 512 KiB worker-stack regression. RAW download and validation commands are in the development guide.

LibRaw is used under its CDDL 1.0 option. Upstream copyright, license texts, and corresponding source are retained in the repository and application resources. No project-wide license has been specified for PhotoStudio's own code; see [third-party notices](Docs/Third-Party-Notices.md) for dependency licensing scope.
