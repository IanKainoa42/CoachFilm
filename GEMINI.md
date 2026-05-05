# CoachFilm

## Project Overview

**CoachFilm** is an iPad-first sports film annotation app. It allows coaches to play videos and draw over them, which is useful for cheerleading, tumbling, golf, and other sports. 

**Key Technologies:**
- **SwiftUI:** The UI is built entirely with SwiftUI, targeting iOS 17.0+.
- **AVKit / AVPlayer:** Handles video playback (`PlayerViewModel`).
- **PencilKit:** Powers the transparent annotation layer (`PKCanvasView` wrapper in `PencilCanvasView.swift`).
- **XcodeGen:** Used for project generation to avoid merge conflicts and keep the repository clean of standard Xcode `.xcodeproj` files.

**Core Components:**
- `FilmRoomView.swift`: The main view containing a ZStack with the video below, canvas on top, and palette/transport controls.
- `PlayerViewModel.swift`: An `ObservableObject` that wraps `AVPlayer`, managing playback state, time, and frame stepping.
- `PencilCanvasView.swift` & `ShapeCanvasView.swift`: Handles drawing inputs (standard strokes and shapes).
- `ToolPaletteView.swift` & `TransportControlsView.swift`: Controls for picking tools and playback.

## Building and Running

Since `.xcodeproj` files are not checked into source control, you need to use XcodeGen to generate them before opening the project.

**First-run Setup:**
```bash
brew install xcodegen        # If not already installed
cd ~/Projects/CoachFilm
xcodegen generate            # Generates CoachFilm.xcodeproj
open CoachFilm.xcodeproj     # Open in Xcode
```

**Running in Xcode:**
1. Select the `CoachFilm` target.
2. Go to `Signing & Capabilities` and set your Development Team.
3. Select an iPad simulator (e.g., iPad Pro 13").
4. Press `Cmd + R` (⌘R) to build and run.

**Testing Changes:**
- If you make changes to the project structure (adding/removing files or assets), you must run `xcodegen generate` again.
- *Reminder from loaded context:* After implementing a feature or making code changes, always build a Mac Catalyst simulation to test the changes. *Note that this project is currently not configured for Mac Catalyst `SUPPORTS_MACCATALYST: NO`, so iOS Simulator testing is the primary path.*

## Development Conventions

- **State Management:** Uses `@StateObject` and `@State` heavily. ViewModels like `PlayerViewModel` manage complex underlying frameworks like `AVFoundation`.
- **UI Paradigms:** The app heavily uses transparent overlays (`ZStack`) to allow drawing on top of video. Touch handling (`isUserInteractionEnabled`) is explicitly managed so touches can pass through to the video scrubber or the drawing canvas depending on the active tool.
- **Privacy:** `PhotosPicker` (iOS 16+) and `.fileImporter` are used for video selection, meaning no special `Info.plist` privacy keys are required.
- **Architecture:** The project employs standard Swift & SwiftUI structural separation, isolating views (`FilmRoomView`), models/state (`PlayerViewModel`, `AnnotationStore`), and custom components.
