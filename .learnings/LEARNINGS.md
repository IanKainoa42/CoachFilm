# CoachFilm Learnings

## 2026-05-11 — Stale simulator install masquerades as code regression

- **Category:** correction
- **What happened:** User reported "drawing doesn't work at all" right after a
  series of code edits to `AnnotatedVideoExporter.swift` (bisect steps). The
  drawing code was untouched, but the simulator was running an intermediate
  build. Spent time hunting in the wrong place (ZoomableContainer gesture
  conflicts, ShapeCanvasView hit-testing, live-mode wipe) before realizing the
  install was stale.
- **Rule:** When a user-reported symptom contradicts the code (drawing worked
  5 minutes ago, code paths unchanged, but "doesn't draw"), suspect the build/
  install pipeline FIRST: rebuild + uninstall + reinstall + relaunch before
  patching code. Cost of a clean reinstall is < 30s; cost of false-trail
  debugging is much higher.
- **How to apply:** Any time the user reports a regression in a code path
  that wasn't touched this session, do `xcodebuild + simctl uninstall +
  install + launch` before diagnosing the code.

## 2026-05-11 — iOS 26 simulator: AVVideoCompositionCoreAnimationTool crashes in IOSurfaceCreate (RESOLVED — replaced with custom AVVideoCompositing)

- **Category:** knowledge_gap → best_practice
- **What happened:** Annotated-MP4 export crashed on iPad Pro 13" sim (iOS
  26.4) with EXC_BREAKPOINT on `com.apple.coremedia.basicvideocompositor.output`,
  stack: `_xpc_api_misuse → _xpc_shmem_create_with_prot → IOSurfaceCreate →
  CA::Render::Image::retain_iosurface()` during the offline composite render.
- **Bisect (final):**
  1. Skipping annotation sublayers — STILL CRASHES.
  2. `parentLayer.isGeometryFlipped = false` — STILL CRASHES.
  3. No `videoComposition` at all — WORKS.
  4. `videoComposition` set but `animationTool = nil` — WORKS.
- **Root cause:** `AVVideoCompositionCoreAnimationTool` itself, on the iOS
  26.4 simulator, calls into IOSurface XPC in a way that misuses the API.
  Not triggered by our content — reproducible with a bare parent+videoLayer
  with zero sublayers. Real iOS device path *probably* worked, but using a
  single code path everywhere is safer than two.
- **Fix:** Replaced the `AVVideoCompositionCoreAnimationTool` path with a
  custom `AVVideoCompositing` (`AnnotationCompositor`) that pre-rasterizes
  each annotation to a `CIImage` and composites it over the source frame
  via `CIImage.composited(over:)` in `startRequest`. No CALayer, no
  IOSurface XPC. Confirmed working on iOS 26.4 sim and on ianPad (iPad
  Air 11" M3, real device) on 2026-05-11.
- **Rule:** For time-windowed annotation burn-in, prefer a custom
  `AVVideoCompositing` over `AVVideoCompositionCoreAnimationTool`. The
  CoreAnimation tool is the legacy/easy path but is fragile across iOS
  versions and (apparently) the simulator. Subclass
  `AVMutableVideoCompositionInstruction` and override `requiredSourceTrackIDs`
  + `passthroughTrackID` via backing storage — they're read-only on the
  mutable parent class.

## 2026-05-10 — In-app AVRoutePickerView ≠ screen mirroring (AirPlay to Mac fails for video)

- **Category:** knowledge_gap
- **What happened:** Built an in-app AirPlay button using `AVRoutePickerView` and
  wired the scene manifest for `UIWindowSceneSessionRoleExternalDisplayNonInteractive`
  so a `CleanFeedView` would appear on a second screen. User AirPlay'd to a
  Mac Studio / MacBook Pro AirPlay Receiver and got audio only — no video,
  no second-scene callback fired. First "fix" was to set
  `player.allowsExternalPlayback = false`, which made it worse (now zero
  video, since the AVPlayer route only carries audio when external playback
  is off).
- **Rule:** There are two completely different "AirPlay" paths on iOS:
  1. **`AVRoutePickerView`** routes the **AVPlayer** (audio +, when
     `allowsExternalPlayback = true`, an H.264 video stream). Works on Apple
     TV. **Mac AirPlay Receiver** routinely accepts the audio but not the
     video stream — there's no app-side fix.
  2. **Control Center → Screen Mirroring** mirrors the iPad's framebuffer
     to the receiver. Works on Mac AirPlay Receiver. The app can't trigger
     this path — only the user can.
  
  And `UIWindowSceneSessionRoleExternalDisplayNonInteractive` only fires
  for a true second `UIScreen` (HDMI, USB-C, some Apple TV configs). It
  does NOT fire for AirPlay to a Mac. The scene manifest is fine to keep
  in place for HDMI/Apple TV scenarios, but it doesn't solve the Mac case.
- **How to apply:** If the user wants "show iPad video + annotations on
  Mac," tell them to use Control Center → Screen Mirroring, not the in-app
  AirPlay button. Don't disable `allowsExternalPlayback` thinking it
  "forces" mirroring — it doesn't. Leave it at the default `true` so the
  in-app button at least works for Apple TV users.

## 2026-05-10 — CAKeyframeAnimation .discrete mode requires keyTimes.count = values.count + 1

- **Category:** knowledge_gap
- **What happened:** Shipped a CAKeyframeAnimation with
  `calculationMode = .discrete`, 2 values `[1.0, 0.0]`, and 2 matching
  keyTimes `[0.0, 0.3]` to animate an overlay layer's opacity. On the
  exported MP4 the overlay appeared on time but never hid — the trailing
  `0.0` value was silently ignored. Took a user round-trip to notice.
- **Rule:** For `.discrete` calculationMode, **`keyTimes.count` must
  equal `values.count + 1`**. The extra trailing keyTime caps the last
  value's range. Equal-count arrays cause Core Animation to drop the
  trailing value with no warning. (For `.linear` / `.cubic` they should
  match; for `.paced` keyTimes is ignored entirely.) Always append a
  final `NSNumber(value: 1.0)` keyTime when building variable-length
  discrete-mode keyframe animations.
- **How to apply:** Any time-windowed CALayer visibility built with
  `CAKeyframeAnimation` + `.discrete` — review the build pattern and
  count keyTimes vs values. If overlays show but never hide, this is
  the first thing to check.

## 2026-05-10 — AVVideoCompositionCoreAnimationTool: prefer two CABasicAnimations over one fractional-keyTime CAKeyframeAnimation

- **Category:** correction
- **What happened:** Built annotated MP4 export using
  `AVVideoCompositionCoreAnimationTool` + a per-annotation CALayer + a
  CAKeyframeAnimation on `opacity` with 6 values and 6 fractional keyTimes
  (`[0, start-ε, start, end, end+ε, 1.0]`) for time-windowing. Exports
  succeeded but no annotations appeared on the output MP4. The
  discriminator (set `layer.opacity = 1.0` unconditionally, no animation)
  confirmed the rendering pipeline was fine — the animation itself was the
  bug. Root cause: when an annotation starts at video t=0, `start = 0` →
  `keyTimes[0] = 0.0` and `keyTimes[1] = max(0, 0 - 0.0001) = 0.0`, so two
  consecutive keyTimes were identical. Core Animation silently dropped the
  animation, layer stayed at its initial `opacity = 0`.
- **Rule:** For time-windowed CALayer visibility in
  `AVVideoCompositionCoreAnimationTool`, use two `CABasicAnimation`s with
  absolute beginTimes (`AVCoreAnimationBeginTimeAtZero + startSeconds` /
  `AVCoreAnimationBeginTimeAtZero + endSeconds`), `duration = 0.001`,
  `fillMode = .forwards`, `isRemovedOnCompletion = false`, and start the
  layer at `opacity = 0`. Each animation toggles the value at an absolute
  point in the video timeline — no fractional keyTimes, no collapse cases.
- **How to apply:** Any AVFoundation Core-Animation overlay that needs to
  appear during `[startTime, endTime]` of an exported video. The
  collapse-on-zero failure mode is silent — Core Animation won't print
  any warning — and the symptom looks identical to a rendering bug, so
  always run the always-on-opacity discriminator first to split the two.

## 2026-05-10 — Re-regression of the pendingCommit fix (was lost in c361551)

- **Category:** correction
- **What happened:** Commit `4b5d1e5` (2026-04-26) introduced the deferred-commit
  pattern in `PencilCanvasView` — `canvasViewDidEndUsingTool` sets
  `pendingCommit = true` and the actual `onUserEndedDrawing` call happens in
  the next `canvasViewDrawingDidChange`. Commit `c361551` (2026-05-04, "color
  picker refactor") rewrote the Coordinator and deleted the pendingCommit
  flag along with `canvasViewDidEndUsingTool`. A later edit re-introduced
  `canvasViewDidEndUsingTool` with the SYNC read of `canvasView.drawing` the
  earlier learning explicitly warned against. The bug stayed latent until a
  flow exercised drawing on a fresh empty annotation; under the new
  edge-rails UI the user hit it immediately.
- **Rule:** The pendingCommit pattern in `PencilCanvasView.Coordinator` is
  load-bearing — DO NOT remove `pendingCommit`, DO NOT read `canvasView.drawing`
  from `canvasViewDidEndUsingTool`, DO NOT collapse the two delegate
  callbacks into one. Any refactor touching `PencilCanvasView` must preserve:
  ```swift
  private var pendingCommit = false
  func canvasViewDidEndUsingTool(_ canvasView: PKCanvasView) {
      pendingCommit = true        // ← do NOT read canvasView.drawing here
  }
  func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
      parent.onDrawingDidChange?(canvasView.drawing)
      if pendingCommit {
          pendingCommit = false
          parent.onUserEndedDrawing(canvasView.drawing)
      }
  }
  ```
- **How to apply:** Treat `PencilCanvasView.swift` as a Known Fragile Area
  for any refactor or Jules pass. Reject any diff that removes `pendingCommit`
  or re-introduces a sync read from `canvasViewDidEndUsingTool`. If the
  regression happens a third time, codify a PostToolUse hook that greps for
  `pendingCommit` after edits to `PencilCanvasView.swift`.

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

## 2026-05-14 — UISwipeGestureRecognizer inside UIScrollView: add to scroll view, not child view

- **Category:** best_practice
- **What happened:** `onTwoFingerSwipeUp` callback was defined in `PencilCanvasView` (inside the `ZoomableContainer` UIScrollView) but the gesture was never wired. Adding a `UISwipeGestureRecognizer` to the `PKCanvasView` (a child of the scroll view) didn't work — the scroll view's `panGestureRecognizer` claimed the touch first because pans start recognizing before swipes reach threshold.
- **Rule:** Multi-finger swipe gestures that need to beat a UIScrollView's pan must be added to the scroll view itself (not a child view), and the pan must be forced to wait: `scrollView.panGestureRecognizer.require(toFail: swipeGR)`. Adding the gesture inside the scroll view hierarchy (even with simultaneous recognition) is unreliable because the pan claims the touch stream too early.
- **How to apply:** Any time a swipe-to-action conflicts with a UIScrollView pan in this project, put the swipe on `ZoomableContainer`'s scroll view and use `require(toFail:)`. Two-finger tap works from inside the hierarchy because taps are discrete and don't compete with pan.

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

## 2026-05-15 — AVPlayerLayer backing layer: don't set playerLayer.frame = bounds in layoutSubviews

- **Category:** best_practice
- **What happened:** `PlayerContainerView` used `override static var layerClass = AVPlayerLayer.self` (backing layer pattern) and called `playerLayer.frame = bounds` in `layoutSubviews`. This fights UIKit's own frame management for the backing layer and can override `videoGravity` calculations, causing fill (resizeAspectFill-like) behavior even when `videoGravity = .resizeAspect` is set.
- **Rule:** When the view's own layer IS the AVPlayerLayer (layerClass override), never set `playerLayer.frame` manually. UIKit owns the backing layer frame. Also enforce `videoGravity` in `updateUIView` to prevent silent resets.

## 2026-05-15 — ignoresSafeArea on video canvas clips content behind home indicator

- **Category:** best_practice
- **What happened:** `videoCanvasStack.ignoresSafeArea()` in the landscape layout made the video canvas fill the entire screen including the home indicator safe area. `resizeAspect` centers the 16:9 content within the full screen bounds, so the bottom edge of the video aligns with the physical screen bottom — hidden behind the home indicator.
- **Rule:** In the landscape layout, use `.ignoresSafeArea()` only on the background color view (for full-bleed black). The video canvas itself should respect safe areas so the content is centered within the visible region.

## 2026-05-15 — Customize drawer ignoresSafeArea causes overlap with right rail on iPhone

- **Category:** best_practice
- **What happened:** The customize drawer HStack used `.ignoresSafeArea()`, making its trailing padding measured from the full screen edge. The right rail uses safe-area-insetted positioning. On iPhone with a Dynamic Island trailing safe area (~26pt), the drawer's trailing edge extended 26pt into the right rail area.
- **Rule:** Use `.ignoresSafeArea(edges: .vertical)` on the customize drawer so horizontal padding aligns with the safe area (where the rail is), but the drawer still fills full screen height.

## 2026-05-17 — AVFoundation preferredTransform vs CIImage: use .oriented(_:), not .transformed(by:)

- **Category:** knowledge_gap
- **What happened:** Custom `AVVideoCompositing` exported annotated MP4s rotated exactly 180° from what AVPlayer displayed. Source preferredTransform was `[a=0, b=-1, c=1, d=0, tx=0, ty=naturalSize.width]` — AVFoundation's "portrait upside-down" matrix. Code did `source.transformed(by: instruction.preferredTransform)` on the CIImage. Result was 180° off. The first probe-fix (removing `compVideoTrack.preferredTransform = preferredXform` from the composition track, on the theory of double-apply) did NOT fix it — proof that the custom compositor's source frame is delivered raw regardless of the composition track's preferredTransform.
- **Root cause:** `preferredTransform` is authored in y-down (UIKit/AVFoundation) coordinate space. `CIImage` is y-up. Applying a y-down-authored rotation matrix to a y-up image via `.transformed(by:)` produces a result that, after the y-flip during render to a y-down `CVPixelBuffer`, comes out rotated 180° from what AVPlayer shows for the same source.
- **Rule:** When applying a video track's `preferredTransform` to a `CIImage` inside a custom `AVVideoCompositing`, do NOT use `.transformed(by: preferredTransform)`. Map the matrix to a `CGImagePropertyOrientation` and use `CIImage.oriented(_:)` — Core Image handles the y-up/y-down conversion correctly. Standard mapping for canonical phone-camera rotations:
  ```
  identity (1,0,0,1)        → .up
  portrait (0,1,-1,0)       → .right        // home button bottom
  portrait UD (0,-1,1,0)    → .left         // home button top (this clip)
  landscape 180° (-1,0,0,-1)→ .down
  ```
- **How to apply:** Any custom `AVVideoCompositing` that needs to rotate the source frame into display orientation. Implementation lives at `AnnotationCompositor.imageOrientation(from:)` in `AnnotatedVideoExporter.swift`. Translate back to origin after `.oriented()` if extent.origin != (0, 0). Also: do NOT set `compVideoTrack.preferredTransform` on the composition track when using a custom compositor — it has no effect on what the compositor sees, and may confuse downstream consumers.

## 2026-05-17 — AVPlayer scrub with .positiveInfinity tolerance latches to keyframes

- **Category:** knowledge_gap
- **What happened:** `ScrubberView` called `seekSmoothly(precise: false)` on every drag onChanged, but `seekSmoothly` used `CMTime.positiveInfinity` for "snappy" tolerance. With long-GOP H.264 (keyframes ~1–2s apart), AVPlayer is allowed to serve the nearest keyframe instead of decoding to the exact frame. Visually: scrubber thumb tracks the finger, displayed video frame freezes between keyframes and only updates on release (which forced precise=true).
- **Rule:** During an interactive scrub, use a tight tolerance (~one frame at 30fps: `CMTime(value: 1, timescale: 30)`), not `.positiveInfinity`. Reserve `.positiveInfinity` for cases where you genuinely don't care which frame is displayed (rare). The cancel-pending-seeks pattern keeps the seek queue from backing up even with tight tolerances.
## 2026-05-18 — SwiftUI `.simultaneousGesture` on a LazyVGrid parent doesn't fire when long-pressing on child Buttons

- **Category:** best_practice
- **What happened:** Adding `.simultaneousGesture(LongPressGesture(minimumDuration: 0.55))` to a LazyVGrid that contains SwiftUI Buttons (with `.buttonStyle(.plain)`) did NOT fire the long-press when the press happened on a Button child. The identical pattern worked fine on a VStack in `EdgeRailView` (landscape rails), so it's specifically a LazyVGrid + Button composition quirk.
- **Rule:** When you need a long-press to fire alongside a Button tap in SwiftUI — especially inside a LazyVGrid — attach the `.simultaneousGesture(LongPressGesture)` to **each Button at the same view-hierarchy level as the tap**, not to the grid container. Optionally also keep one on the parent for the empty padding region.

## 2026-05-18 — project.yml CURRENT_PROJECT_VERSION drifts behind ASC after fastlane runs

- **Category:** best_practice
- **What happened:** Shipping build 13 to TestFlight. project.yml had `CURRENT_PROJECT_VERSION: "4"` but the local Vid-e-Note.ipa (built fresh by fastlane the previous day) was actually build 12. Cause: `fastlane increment_build_number` writes to the xcodeproj, but xcodeproj is rebuilt from project.yml each time `xcodegen generate` runs in the `beta` lane — so the next run would have set version back to 4, then incremented to 5 (≤ 12 already on ASC → upload rejected).
- **Rule:** Before running `fastlane beta`, manually bump `project.yml`'s `CURRENT_PROJECT_VERSION` to **>= the highest build that has ever been built locally or uploaded to ASC**. Confirm via: `unzip -p Vid-e-Note.ipa "Payload/Vid-e-Note.app/Info.plist" | plutil -extract CFBundleVersion raw -` on the most recent local IPA.
- **How to apply:** In any project where the fastlane lane runs `xcodegen generate` before `increment_build_number`, project.yml is the source of truth post-xcodegen — bump it explicitly. Don't rely on `increment_build_number` alone after xcodegen has run.

## 2026-05-23 — Vid-e-Note version keys were xcodegen-default literals, not linked to MARKETING_VERSION/CURRENT_PROJECT_VERSION

- **Category:** correction
- **What happened:** Shipping a bugfix build to TestFlight after 1.0 (build 13) went live. `project.yml` `info.properties` did NOT declare `CFBundleShortVersionString` or `CFBundleVersion`, so `xcodegen generate` wrote its DEFAULTS into `CoachFilm/Info.plist` — `CFBundleShortVersionString` literal `"1.0"` and `CFBundleVersion` literal `"1"`. The `MARKETING_VERSION`/`CURRENT_PROJECT_VERSION` build SETTINGS were never referenced by the plist, so changing `MARKETING_VERSION` to `1.0.1` did NOT change the built bundle's version. Build number only "worked" because `agvtool` (via `increment_build_number`) explicitly rewrites the `CFBundleVersion` plist literal each run. TestFlight rejected two uploads: `90062` (CFBundleShortVersionString 1.0 must be > approved 1.0) and `90186` (train '1.0' closed for new builds).
- **Rule:** In any xcodegen project, declare the version keys in `project.yml` `info.properties` as build-setting references so the plist tracks the source of truth: `CFBundleShortVersionString: "$(MARKETING_VERSION)"` and `CFBundleVersion: "$(CURRENT_PROJECT_VERSION)"`. Otherwise xcodegen silently resets them to `1.0`/`1`.
- **How to apply:** After any version/build bump, VERIFY the BUILT bundle (not project.yml) before uploading: `plutil -extract CFBundleShortVersionString raw <built.app>/Info.plist` and same for CFBundleVersion. A fast sim build + plutil read (~40s) is far cheaper than a ~2.5min archive+upload reject cycle. Once a marketing version is live/approved on the App Store, the next TestFlight upload MUST use a higher CFBundleShortVersionString — bump MARKETING_VERSION.

## 2026-05-23 — SwiftUI overlay: Color.clear swallows taps for views beneath it

- **Category:** correction
- **What happened:** Building the first-launch `IntroView` onboarding overlay, the floating card was centered with `ZStack(alignment:) { Color.clear; IntroCard(...) }.frame(maxWidth:.infinity, maxHeight:.infinity)`. The full-screen `Color.clear` rendered ABOVE the interactive `Skip` pill (which lived in an earlier ZStack layer). `Color.clear` is hit-testable in SwiftUI, so it silently intercepted every tap meant for Skip — the button was dead on all four screens. The card's own CTAs still worked because they sat above the clear within the same sub-layer.
- **Rule:** Never use a full-screen `Color.clear` as a ZStack spacer ABOVE interactive content. To position a single child within available space, apply `.frame(maxWidth:.infinity, maxHeight:.infinity, alignment:)` directly to that child — a frame adds no hittable surface, whereas `Color.clear` does. If you must keep the clear, add `.allowsHitTesting(false)`.
- **How to apply:** When layering an onboarding/modal overlay, audit z-order for any `Color`/`Rectangle`/`.background(...)` that spans the screen above a button. Decorative chrome layers should carry `.allowsHitTesting(false)`.

## 2026-05-23 — Driving taps into the iOS Simulator: cliclick fails, simctl has no tap

- **Category:** knowledge_gap
- **What happened:** Tried to verify onboarding button taps by automating clicks into the booted Simulator. `xcrun simctl` has no tap command. `cliclick c:x,y` silently no-ops against the Simulator (synthetic CGEvents need Accessibility/Input-Monitoring permission that cliclick's binary lacks). `osascript`/System Events DID work for the Simulator MENU (`click menu item "Rotate Right" of menu "Device"`) because Terminal already holds the System Events accessibility grant — but System Events cannot reach SwiftUI buttons rendered inside the Simulator's Metal surface (they aren't exposed as AXUIElements).
- **Rule:** Don't rely on coordinate-clicking to verify in-app Simulator interactions. Verify behavior deterministically instead: (1) screenshot each state via `-IntroScreen N`-style DEBUG launch args; (2) read/assert persisted state from the app container plist (`xcrun simctl get_app_container <dev> <bid> data` → `Library/Preferences/<bid>.plist`); (3) toggle a stored flag and relaunch to confirm gating. For true end-to-end tap coverage, write an XCUITest. Reserve the real device/TestFlight for human tap confirmation.
- **How to apply:** `simctl io <dev> screenshot` requires a BOOTED device (it errors "Unable to lookup in current state: Shutdown"). To position the Simulator window deterministically, `osascript ... set position of window 1 to {x,y}` works; screencapture `-R x,y,w,h` is 1:1 with points on a 100%-scaling display.

## 2026-05-24 — DEBUG launch-arg backdoors that change starting state are a testing footgun

- **Category:** correction
- **What happened:** Added a `#if DEBUG` `-IntroScreen N` launch arg to `IntroView` to screenshot specific onboarding pages. After my last `simctl launch ... -IntroScreen 3`, the app was left sitting on the last page; Ian opened the sim and reported "the relaunch started on the last page of onboarding" — looked like a persistence/start-page bug. The shipped Release build was never affected (arg is compiled out), but the leftover Debug state caused real confusion.
- **Rule:** Don't ship DEBUG launch args that change a view's STARTING state and leave them in. Use them transiently and remove once the screenshots are captured. A reset-style arg (`-ResetIntro`, which only clears persisted state so the flow starts from the top) is fine to keep; a jump-to-arbitrary-state arg is not. Always leave the simulator in a clean default state after capturing.
- **How to apply:** When a user reports a "starting on wrong screen / persistence" bug right after I drove the sim with launch args, first suspect leftover sim state, not a code bug. Verify Release behavior by reasoning about the `#if DEBUG` boundary before assuming a real defect.

## 2026-05-24 — Git commit signing via 1Password SSH agent: transient failure + misleading "No signature"

- **Category:** knowledge_gap
- **What happened:** Mid-session, `git commit` started failing with `error: 1Password: failed to fill whole buffer / fatal: failed to write commit object` (repo signs commits, `gpg.format=ssh`, key via 1Password SSH agent). The agent had locked. Committing `--no-gpg-sign` worked; a follow-up `git commit --amend -S` then succeeded (agent had recovered). `git log --show-signature` printed `No signature` + `error: gpg.ssh.allowedSignersFile needs to be configured` — which looks like the commit is UNSIGNED but only means git can't VERIFY ssh signatures without an allowed-signers file.
- **Rule:** "failed to fill whole buffer" = 1Password SSH agent locked/unresponsive; retry (it often recovers) or have Ian unlock 1Password. To check whether a commit is actually signed, don't trust `--show-signature` (verification needs `allowedSignersFile`); instead check for the header directly: `git cat-file commit HEAD | grep -c gpgsig` (1 = signed). To keep work durable while signing is blocked, `git commit --no-gpg-sign` locally (don't push), then `git commit --amend -S --no-edit` once the agent is back.
