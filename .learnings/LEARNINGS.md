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

## 2026-04-26 — PKCanvasViewDelegate.canvasViewDidEndUsingTool fires before drawing settles

- **Category:** knowledge_gap
- **What happened:** Captured `canvasView.drawing` synchronously in
  `canvasViewDidEndUsingTool` and got the PRE-stroke drawing — PencilKit
  hasn't committed the just-finished stroke yet at that point. Saving that
  empty drawing to the active annotation made `deleteIfEmpty` purge it,
  cascading into a `loadIntoCanvas(nil)` that wiped the visible stroke.
- **Rule:** When you need the final drawing after a stroke ends, dispatch
  the read to the next runloop tick:
  ```swift
  func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
      DispatchQueue.main.async { [weak canvasView] in
          guard let canvasView else { return }
          // canvasView.drawing now includes the just-completed stroke
      }
  }
  ```
  Or use `canvasViewDrawingDidChange` as the actual commit trigger and treat
  `canvasViewDidEndUsingTool` only as "user is no longer touching" signal.
