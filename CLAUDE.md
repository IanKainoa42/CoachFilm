# CoachFilm / Vid-e-Note Agent Notes

## Project identity

- Repo: `IanKainoa42/CoachFilm`
- Local path: `/Users/ianrichardson/Projects/CoachFilm`
- Product/app display name: `Vid-e-Note`
- Bundle ID: `com.ianrichardson.coachfilm`
- Scheme/target: `Vid-e-Note`
- Stack: SwiftUI + AVKit/AVPlayer + PencilKit, targeting iOS 17.0+ with iPhone/iPad families enabled.
- Primary use case: iPad-first, **general-purpose** video annotation/telestrator app for reviewing any video and drawing time-bound notes over playback. NOT coaching/sports-specific — user-facing copy must stay domain-neutral (no "coach", "athletes", "plays", "practice"). `CoachFilm` is only the repo/bundle codename; the product name shown to users is **Vid-E-Note**.

## XcodeGen is required

`project.yml` is the source of truth. The `.xcodeproj` is generated and ignored by git.

Before opening, building, archiving, or changing project settings:

```bash
cd /Users/ianrichardson/Projects/CoachFilm
xcodegen generate
open Vid-e-Note.xcodeproj
```

Do not make durable edits directly in `Vid-e-Note.xcodeproj` or `CoachFilm/Info.plist` when the value is represented in `project.yml`. XcodeGen rewrites the project file and `Info.plist` from `project.yml`.

Important `project.yml` facts:

- `PRODUCT_BUNDLE_IDENTIFIER`: `com.ianrichardson.coachfilm`
- `MARKETING_VERSION`: `1.0`
- `CURRENT_PROJECT_VERSION`: source of truth after XcodeGen runs
- `CFBundleIconName` and other generated plist keys live under `targets.Vid-e-Note.info.properties`
- Release signing uses provisioning profile `com.ianrichardson.coachfilm AppStore`

Before running a TestFlight lane, ensure `CURRENT_PROJECT_VERSION` in `project.yml` is >= the highest uploaded/local build, because `fastlane beta` runs `xcodegen generate` before `increment_build_number`.

## Build and validation commands

Generate first:

```bash
xcodegen generate
```

Typical iPad simulator build:

```bash
xcodebuild \
  -project Vid-e-Note.xcodeproj \
  -scheme Vid-e-Note \
  -destination 'platform=iOS Simulator,name=iPad Pro (13-inch) (M4)' \
  build
```

If you use Mac Catalyst during development, kill the old app before reopening so `open` does not just foreground a stale build:

```bash
killall "Vid-e-Note" 2>/dev/null || true
```

If a user reports a regression in a code path that was not touched, suspect a stale simulator/device install before patching code: rebuild, uninstall, reinstall, and relaunch first.

No test target is currently documented in the repo. If you add one, update this file with the exact `xcodebuild test` command.

## Fastlane setup

Fastlane lives in `fastlane/Fastfile`.

Available lanes:

- `fastlane ios produce_app` — historical first-app registration lane; App Store Connect app creation may still require manual web UI steps depending on Apple API behavior.
- `fastlane ios set_note build:<number> note:'...'` — updates TestFlight “what to test” text for an existing build.
- `fastlane ios beta` — runs `xcodegen generate`, increments the generated Xcode project build number, builds an app-store archive, and uploads to TestFlight.

Release lane notes:

- The lane uses App Store Connect API-key auth from the local `~/.appstoreconnect/private_keys/` key directory. Do not print or commit key material.
- `gym` sets `uploadSymbols: false` to avoid the macOS 26/OpenRsync `-E` incompatibility seen during export.
- If export/archive hits an rsync/OpenRsync error, retry with Apple system tools first in PATH: `PATH=/usr/bin:/bin:/usr/sbin:/sbin`.

## Known fragile areas

| Area | Files | Guardrail |
|---|---|---|
| PencilKit stroke commit | `PencilCanvasView.swift` | Preserve the `pendingCommit` pattern. Do not read `canvasView.drawing` from `canvasViewDidEndUsingTool`; set `pendingCommit = true` there and commit from `canvasViewDrawingDidChange` after PencilKit has appended the stroke. |
| SwiftUI state touching `PKCanvasView` | `FilmRoomView.swift`, `PencilCanvasView.swift` | Any `.onChange` or state sync that mutates the canvas must avoid wiping in-progress gestures. Guard active gestures and re-resolve after they end. |
| Annotated MP4 export | `AnnotatedVideoExporter.swift` | Use the custom `AVVideoCompositing` path. Do not reintroduce `AVVideoCompositionCoreAnimationTool` for time-windowed overlays; it crashed on iOS 26 simulator. |
| Video orientation in compositor | `AnnotatedVideoExporter.swift` | Convert `preferredTransform` to `CGImagePropertyOrientation` and use `CIImage.oriented(_)`, not raw `.transformed(by:)`. Do not set `compVideoTrack.preferredTransform` on the composition track for the custom compositor path. |
| AVPlayer backing layer | `VideoPlayerView.swift` | When the view’s backing layer is `AVPlayerLayer`, do not manually set `playerLayer.frame = bounds` in `layoutSubviews`; UIKit owns the backing-layer frame. Keep `videoGravity = .resizeAspect`. |
| Safe-area video layout | `FilmRoomView.swift` | Do not put `.ignoresSafeArea()` on the video canvas in landscape. Full-bleed black backgrounds may ignore safe areas; video content should not clip behind the home indicator. |
| AirPlay/external display | `CleanFeedView.swift`, `ExternalDisplaySceneDelegate.swift`, `FilmRoomView.swift` | `AVRoutePickerView` routes AVPlayer output and is not the same as Control Center screen mirroring. Do not set `allowsExternalPlayback = false` to “force” mirroring. External-display scenes fire for real second screens, not Mac AirPlay Receiver mirroring. |
| Zoom + gestures | `ZoomableContainer.swift`, `PencilCanvasView.swift` | Multi-finger swipes that must beat `UIScrollView` pan belong on the scroll view itself with `scrollView.panGestureRecognizer.require(toFail:)`. LazyVGrid + Button long-press gestures should be attached to each Button, not only a parent grid. |
| Scrubbing precision | `ScrubberView.swift`, `PlayerViewModel.swift` | During interactive scrub, use tight seek tolerance around one frame. Avoid `.positiveInfinity`, which can latch to keyframes and make the displayed frame freeze while the thumb moves. |
| Build numbers | `project.yml`, `fastlane/Fastfile` | Because XcodeGen regenerates the project before fastlane increments, bump `CURRENT_PROJECT_VERSION` in `project.yml` explicitly before TestFlight uploads. |

## App Store screenshots

CoachFilm is not enrolled in `~/.config/appstore-auto/repos.txt` yet. That automation expects one repo path per line and each enrolled repo must have `.appstore/capture.md`. Do not add this repo to the screenshot LaunchAgent list until the desired screenshot scenes are specified and `.appstore/capture.md` exists.
