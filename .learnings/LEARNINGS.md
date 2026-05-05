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

## 2026-04-26 — TestFlight first-upload checklist (App Store Connect API gaps)

- **Category:** best_practice
- **What happened:** Pushing CoachFilm v1 to TestFlight surfaced four
  sequential blockers, none documented as a single workflow:
  1. **App entry creation:** ASC public API does NOT allow `POST /v1/apps`
     (returns 403 `FORBIDDEN_ERROR` "The resource 'apps' does not allow
     'CREATE'"). Only GET/UPDATE. `fastlane produce` won't work with API
     key auth either — it needs Apple ID + password (Spaceship/private
     API). User must create the app entry manually in
     https://appstoreconnect.apple.com/apps before any upload can succeed.
  2. **Bundle ID registration:** `POST /v1/bundleIds` DOES work via API
     (with attributes `identifier`, `name`, `platform: "IOS"`). Do this
     before asking the user to create the app — the bundle ID then shows
     up in the ASC web UI dropdown.
  3. **rsync incompatibility:** `xcodebuild -exportArchive` fails with
     `rsync error: syntax or usage error (code 1)` / `unexpected end of
     file` if `/opt/local/bin/rsync` (MacPorts 2.6.9) or any non-Apple
     rsync is first in PATH. Workaround:
     `PATH=/usr/bin:/bin:/usr/sbin:/sbin xcodebuild -exportArchive ...`
     Apple's openrsync at `/usr/bin/rsync` is what the IDE pipeline
     expects.
  4. **Icon + Info.plist:** Upload rejected with errors 90713 (missing
     `CFBundleIconName`) and 90023 (missing 152x152 iPad icon). Fix:
     create `Assets.xcassets/AppIcon.appiconset/` with single 1024x1024
     PNG using the Xcode-14+ unified Contents.json schema (one image,
     idiom `universal`, platform `ios`); add `CFBundleIconName: AppIcon`
     to Info.plist; set `ASSETCATALOG_COMPILER_APPICON_NAME: AppIcon`.
- **Rule:** First-upload checklist for an iOS app to TestFlight via CLI:
  1. Register bundle ID via `POST /v1/bundleIds`
  2. Direct user to create app entry in ASC web UI (no API alternative)
  3. Add `Assets.xcassets/AppIcon.appiconset` with 1024×1024 single-size
     image + Contents.json + `CFBundleIconName` in Info.plist
  4. Use clean PATH (`PATH=/usr/bin:/bin:/usr/sbin:/sbin`) for
     `xcodebuild -exportArchive`
  5. Upload IPA: `xcrun altool --upload-app -t ios -f ... --apiKey K
     --apiIssuer I`
- **How to apply:** Any first-time TestFlight push for a brand-new app
  bundle ID. Skip step 4 if `which rsync` shows `/usr/bin/rsync` already.

## 2026-04-26 — xcodegen regenerates Info.plist from project.yml

- **Category:** correction
- **What happened:** Edited Info.plist directly to add `CFBundleIconName`,
  then ran `xcodegen` (it was already needed for build settings changes).
  xcodegen rewrote Info.plist from `project.yml`'s `info.properties`,
  silently dropping the manual key. Next archive upload failed because
  the key was gone again.
- **Rule:** When `info.path` and `info.properties` are set in project.yml,
  xcodegen owns Info.plist. Add new plist keys to `info.properties` in
  project.yml, never edit Info.plist directly. To check: look for
  `info.properties:` in project.yml — if present, xcodegen rewrites the
  plist on every run.
- **How to apply:** Any project that uses xcodegen with declared
  `info.properties`. Symptom is a plist edit "disappearing" after a
  rebuild.

## 2026-05-04 — Rebuilding and reopening Mac Catalyst apps requires explicitly killing the old process first

- **Category:** best_practice
- **What happened:** I rebuilt a Mac Catalyst app using `xcodebuild` and then used `open .../CoachFilm.app` to launch it. The `open` command simply brought the existing, currently running instance of the app to the foreground instead of launching the newly built version. The user thought I was lying about the successful rebuild and fix because they were still seeing the old version of the app.
- **Rule:** Before (or immediately after) rebuilding a Mac Catalyst app, explicitly kill the existing process using `killall "App Name"` (e.g., `killall CoachFilm || true`) to ensure the old instance is closed. Then, when `open` is called, it will launch the newly built executable.
- **How to apply:** Whenever using `xcodebuild` followed by `open` for a Mac Catalyst app, always prepend or insert a `killall` command to terminate the old process.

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
