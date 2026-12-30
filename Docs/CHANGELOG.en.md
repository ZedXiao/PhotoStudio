# Changelog

[简体中文](CHANGELOG.md) | **English** · [Project home](../README.en.md)

This log summarizes existing version notes. Linked original records preserve implementation and verification details in Chinese. The README and development guide describe current behavior.

## 1.6.0 (build 25) — 2026-12-30

- Press G to compare four photos and D to switch panes. Zoom and pan follow the display refresh cycle. Two-photo and four-photo comparisons have independent sync switches, both on by default.
- Press F to inspect eyes and faces at 100% using on-device detection. Press J to highlight clipped channels in red and deep shadows in blue. The overlay reflects the rendered preview and cannot establish RAW sensor clipping.
- Choose to advance after rating, flagging, either action or both. Auto-advance skips companions synced by the edit. Manual navigation still visits each visible file.
- Group matching RAW and standard files, click the progress count to filter photos, or press ⌘/ to customize shortcuts. Grouping and auto-advance default to off.

## 1.4.1 (build 19) — 2026-12-29

- Press C to compare. Click either pane or use [ and ] to activate it. Drag thumbnails to either pane, Option-click for left, or Shift-click for right. Press S to swap. Pane locks prevent replacement while allowing reviews and deletion.
- Press ⌘E to export originals by selection, list, picks or rating range. Preview counts and size. Existing files are skipped.
- Ratings and flags sync between RAW files and matching images in the same folder. Both directions default to on and can be disabled independently. Only new edits sync.
- Immersive mode shows filenames. Preview arrows appear on hover, clear of the floating EXIF and histogram panels. Press ⌘/ to search shortcuts.

## 1.4.0 (build 13) — 2026-12-29

- Combine rating, flag, format and analysis filters. Changing a filter clears multi-selection.
- Command-click to toggle, Shift-click to extend, ⌘A to select the current list and ⇧⌘A to return to one photo. Apply ratings or flags in bulk. The More menu copies or moves selected originals without overwriting existing files. Batch trash includes only listed files. ⌘Z restores the last trash operation in this window. Folder moves cannot be undone.
- Press C to pin a reference and compare another photo with synchronized zoom and pan. The arrow keys change the right image. Swap to review the other photo. I toggles the EXIF panel alongside the histogram (H).
- Start local analysis with the sparkles button. Vision compares the 32 most recently active groups in file order. Aesthetics and local edge sharpness inform suggestions. Review individual groups, suggested picks and possible blur. Photos stay local and suggestions never modify files or manual ratings.

Analysis uses thumbnails up to 512 pixels across, honors Include RAW and ignores other filters. Each visible format is evaluated independently. Results are held in memory until the folder or RAW scope changes, or a rescan finds changes. Distant matches can be missed. Use Space to verify sharpness at actual size, especially with haze, noise or shallow depth of field.

## 1.3.0 (build 12) — 2026-12-28

- Check for signed updates from GitHub Releases in the app menu or Settings, install and relaunch.
- Index visible photos, reuse directional prefetches, cache thumbnails on disk and show temporary RAW previews.
- Show Trash previews and totals, remember confirmed choices only, stop on primary failure and support one-step undo.
- Add immersive viewing, canvas backgrounds, thumbnail sizing, ratings and flags, RGB and luma histograms and hold-Space inspection.

[Release notes](releases/v1.3.0.md)

## 1.2.7 (build 11) — 2026-11-03

- Refresh the app icon with a pale background, blue/turquoise aperture, and warm yellow center, with consistent rounded corners and transparent edges at every size.
- Add reproducible Release packaging for a drag-install DMG, ZIP, and SHA-256 checksums.
- Use ad hoc signing, without Apple Developer ID signing or Apple notarization; keep the existing minimum OS and Apple Silicon support scope.

[Release notes](releases/v1.2.7.md) · [Implementation and verification record](PhotoStudio-1.2.7.md) · [Icon design record](AppIcon-Design.md)

## 1.2.6 (build 10) — 2026-11-03

- Give the thumbnail panel's arrow tab a gentle 36 pt flat top, with an overall width of 104 pt and height of 10 pt.
- Join each shoulder smoothly to the panel edge using three cubic curves, preserving shadow space and fixed-size slide dismissal.

[Original record](PhotoStudio-1.2.6.md)

## 1.2.5 (build 9) — 2026-11-03

- Reserve 24 pt for native glass shadows, fixing rectangular clipping around rounded corners and residual shadows after dismissal.
- Enlarge the arrow hit area while retaining the fixed preview, filmstrip, and 220 ms slide.

[Original record](PhotoStudio-1.2.5.md)

## 1.2.4 (build 8) — 2026-11-03

- Keep large thumbnails at a fixed size and slide the entire panel down with a 220 ms ease-out transition to reveal the filmstrip.
- Allow reversal during animation; keep preview geometry and zoom/pan out of the layout animation and switch directly with Reduce Motion.

[Original record](PhotoStudio-1.2.4.md)

## 1.2.3 (build 7) — 2026-11-03

- Make the overview a bottom overlay, preserving the main preview's fit scale and 100% pan position.
- Add an integrated glass arrow tab on the panel's top edge for opening and closing the overview.

[Original record](PhotoStudio-1.2.3.md)

## 1.2.2 (build 6) — 2026-11-03

- Share one glass panel between overview and filmstrip with a unified expansion/dismissal path, reducing preview reinsertion jumps.
- Unify Esc, double-click, and button dismissal; disable main-image zoom controls while the overview is open.

[Original record](PhotoStudio-1.2.2.md)

## 1.2.1 (build 5)

- Use stable identifiers and fixed-height native sidebar rows, with loading and failure states shown inside the corresponding row.
- Move deletion confirmation into a single glass panel in the current window, managing focus, Esc, Return, and disabled background controls.

[Original record](PhotoStudio-1.2.1.md)

## 1.2.0 (build 4) — 2026-11-02

- Introduce an on-demand folder tree, independent RAW/expansion preferences per directory, and restoration of the last visited subdirectory.
- Add a large-thumbnail overview, floating preview arrows, and trackpad navigation limited to one photo per gesture.
- Fix portrait and landscape centering, persist companion-RAW deletion preferences, and move bookmark creation off the main thread.
- Expand core coverage to 18 tests for directories, preferences, gestures, and existing decoding regressions.

[Original record and interaction verification](PhotoStudio-1.2.0.md)

## 1.1.0

- Align the minimum system and all deployment declarations to macOS 26.0 and adopt native Liquid Glass.
- Retain system windows, sidebar, and toolbar, without applying glass material to photo pixels.

[Original record](Liquid-Glass-1.1.0.md)

## 1.0.1

- Heap-allocate LibRaw instances in full decoding, thumbnail, and orientation entry points to fix background-worker stack overflow.
- Add a 512 KiB worker-stack regression and `PhotoStudioProbe --worker` so sample validation exercises background execution.

[Fix details](Crash-Fix-1.0.1.md) · [Early UI verification](UI-Validation.md)
