# CoachFilm

iPad-first sports film annotation app. Play video, draw on top of it. Built for cheerleading, tumbling, golf, and any sport where a coach reviews film.

## Stack

- SwiftUI (iPadOS 17+)
- AVKit / AVPlayer for playback
- PencilKit for the transparent annotation layer
- XcodeGen for project generation (no `.xcodeproj` checked in)

## First-run setup

```bash
brew install xcodegen        # if you don't have it
cd ~/Projects/CoachFilm
xcodegen generate
open CoachFilm.xcodeproj
```

In Xcode:

1. Select the `CoachFilm` target → Signing & Capabilities → set your Team.
2. Pick an iPad simulator (iPad Pro 13" recommended).
3. ⌘R.

A 10-second `sample.mp4` test pattern is bundled in `CoachFilm/Resources/sample.mp4`. Replace it with real footage at any time — same filename, same path.

## Files

| File | Role |
|---|---|
| `CoachFilmApp.swift` | App entry, dark mode, hides status bar |
| `FilmRoomView.swift` | ZStack: video below, canvas on top, palette + transport overlays |
| `PlayerViewModel.swift` | Owns `AVPlayer`, exposes time / play state, frame stepping |
| `VideoPlayerView.swift` | `UIViewRepresentable` wrapping `AVPlayerLayer`, touches disabled |
| `PencilCanvasView.swift` | `PKCanvasView` wrapper, transparent, tool switching |
| `ToolPaletteView.swift` | Pen / highlighter / red / eraser / clear, draw-mode toggle |
| `TransportControlsView.swift` | Frame back, play/pause, frame forward, scrubber |
| `VideoImport.swift` | `Transferable` for PhotosPicker + temp-copy helper for `.fileImporter` |

## Notes

- No `Info.plist` privacy keys required — `PhotosPicker` (iOS 16+) is out-of-process and `.fileImporter` uses the system document picker.
- `VideoPlayerView` sets `isUserInteractionEnabled = false` so taps fall through to the canvas.
- The draw-mode toggle (top-left of the palette) controls `allowsHitTesting` on the canvas — turn it off to scrub through controls without leaving stray strokes.
- Imported videos are copied into the app's temp dir before playback so security-scoped Files URLs don't expire mid-playback. The bundled `sample.mp4` is still selectable from the source menu as a fallback.

## Test checklist

- [ ] App launches in landscape on an iPad simulator
- [ ] `sample.mp4` is visible and fills the screen letterboxed
- [ ] Play/pause button toggles playback and updates the icon
- [ ] Scrubber drags update the playhead and resume-from-paused works
- [ ] Frame forward / backward step exactly one frame at a time when paused
- [ ] Drawing on the canvas with a finger leaves a yellow stroke by default
- [ ] Switching to highlighter / red pen / eraser changes the next stroke
- [ ] Clear button wipes the canvas
- [ ] Toggling draw-mode off allows the scrubber and buttons to receive touches without inking
- [ ] On a real iPad with Apple Pencil, Pencil input draws and finger input still works (`drawingPolicy = .anyInput`)
- [ ] Top-left tray menu → **Photos** picks a video from the photo library and starts playing it
- [ ] Top-left tray menu → **Files** picks a video from iCloud Drive / on-device Files and starts playing it
- [ ] Top-left tray menu → **Sample** restores the bundled test video
- [ ] Loading a new video resets the canvas and the scrubber to 0

## Next steps (post-MVP)

1. **Persist annotations per timestamp** — keyframe-bound `PKDrawing`s, fade in/out as the playhead crosses them.
2. **Snapshot export** — render `AVPlayerLayer` + canvas to a PNG for sharing to athletes.
3. **Variable-speed playback** — 0.25× / 0.5× / 1× / 2× via `player.rate`.
4. **A/B clip comparison** — split-screen two players for before/after.
5. **Telestrator presets** — arrows, angle measurement, freeze-frame stamps.
6. **Session save** — bundle video + annotations + notes into a shareable package.
