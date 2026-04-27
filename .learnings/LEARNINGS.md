# CoachFilm Learnings

## 2026-04-26 — `.onChange` on representable state can wipe in-progress UIKit gestures

- **Category:** correction
- **What happened:** Setting `activeAnnotationID` from a PKCanvasViewDelegate
  callback (`canvasViewDidBeginUsingTool`) triggered `.onChange(of: activeAnnotationID)`
  in the parent SwiftUI view, which called `canvas.drawing = annotation.drawing`
  on the underlying PKCanvasView. PKCanvasView was mid-stroke; the assignment
  cleared the in-progress stroke and the pen looked broken.
- **Rule:** Whenever a SwiftUI `.onChange` reaches into a `UIViewRepresentable`
  view to mutate its visual state (drawing, text, scroll position, etc.), guard
  against doing it while the user is in an active gesture on that view. Use a
  `@State` flag set on touch-begin and cleared on touch-end. Re-resolve state
  explicitly after the gesture ends.

## 2026-04-26 — PKCanvasViewDelegate.canvasViewDidEndUsingTool fires before drawing settles — async dispatch is NOT enough

- **Category:** knowledge_gap
- **What happened:** Captured `canvasView.drawing` synchronously in
  `canvasViewDidEndUsingTool` and got the PRE-stroke drawing. First tried
  `DispatchQueue.main.async` — that was ALSO too early. The stroke commit
  to `drawing.strokes` happens on a later runloop than the next tick.
  Reading after one async tick still gave 0 strokes, which let
  `deleteIfEmpty` purge the annotation, which cascaded into
  `loadIntoCanvas(nil)` resetting `canvas.drawing` BEFORE PencilKit ever
  committed the stroke. The user's stroke was eaten before it ever existed
  in the model.
- **Rule:** Don't read `canvas.drawing` from `canvasViewDidEndUsingTool` at
  all (sync or via `DispatchQueue.main.async`). Instead, set a
  `pendingCommit = true` flag in `canvasViewDidEndUsingTool` and read the
  drawing in `canvasViewDrawingDidChange` — that delegate fires only AFTER
  the stroke is actually appended to `drawing.strokes`. This is the only
  reliable signal that the stroke has committed.
  ```swift
  private var pendingCommit = false
  func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
      pendingCommit = true
  }
  func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
      if pendingCommit {
          pendingCommit = false
          parent.onUserEndedDrawing(canvasView.drawing)
      }
  }
  ```
- **How to apply:** Any time you need the final drawing state after Pencil
  input ends. Don't trust async dispatch ticks for PencilKit commits.

## 2026-04-26 — `print()` from iOS apps does NOT reach idevicesyslog reliably

- **Category:** knowledge_gap
- **What happened:** Added `print("[CoachFilm] ...")` for diagnostics, set
  up `idevicesyslog -p CoachFilm | grep CoachFilm` to capture output. Got
  zero events even with the user actively drawing strokes. Switched to
  `NSLog` and discovered idevicesyslog couldn't see the device anyway
  (`idevice_id -l` returned empty — libimobiledevice can't see iPads
  connected wirelessly via CoreDevice).
- **Rule:** For physical-iPad debugging when you can't use the Xcode
  console:
  1. `idevicesyslog` requires libimobiledevice pairing, which doesn't work
     for WiFi-only / CoreDevice-paired iPads. `xcrun devicectl` works for
     install/launch but has NO log streaming subcommand.
  2. Easiest workaround: render diagnostics on-screen as a SwiftUI overlay
     (e.g. `@State private var debugLog: [String] = []` with a small
     monospaced text view in the corner). User can read values directly off
     the iPad. Use `.allowsHitTesting(false)` so it doesn't intercept input.
  3. If you must use logs, prefer `NSLog` (or `os_log`) over `print` — it
     reaches more transports.
- **How to apply:** When debugging physical iPad behavior and the simulator
  doesn't reproduce. Skip the log-streaming attempt entirely for
  CoreDevice-only iPads — go straight to on-screen overlay.
