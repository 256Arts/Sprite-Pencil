# AGENTS.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Sprite Pencil is a native iOS/iPadOS/macCatalyst pixel-art editor written in Swift/SwiftUI. The Xcode project (`Sprite Pencil.xcodeproj`) builds three targets:

- **Sprite Pencil** (`com.jaydenirwin.spritepencil`) — the main document-based app (`iOS/`).
- **Sprite Pencil Messages** (`com.jaydenirwin.spritepencil.messages`) — an iMessage app extension (`Messages/`).
- **SpriteWidgetExtension** (`com.jaydenirwin.spritepencil.SpriteWidget`) — a WidgetKit widget (`Widget/`).

The three targets share the app group `group.com.jaydenirwin.spritepencil` (see `SpritePencilApp.spritePencilAppGroupID`), which is how sprites are handed between the app, the Messages extension, and external apps (via the `Import.png` / `importSpriteName` keys in the group's `UserDefaults`).

## Building

Open `Sprite Pencil.xcodeproj` in Xcode and build/run via the **Sprite Pencil** scheme (or **Sprite Pencil Messages** for the iMessage extension). The `SpritePencilTests` target (Swift Testing) runs on the **Sprite Pencil** scheme.

Swift Package dependencies are resolved automatically by Xcode (`Sprite Pencil.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved`). If resolution gets stuck, use File ▸ Packages ▸ Reset Package Caches in Xcode.

## Architecture

### SpritePencilKit is the engine; this repo is the UI

The entire drawing engine lives in an **external Swift package, `SpritePencilKit`** (`https://github.com/256Arts/SpritePencilKit`). This repo contains only the app shells, SwiftUI UI, and app-specific models. Almost every core type is imported from the kit, including:

- `DocumentController` — the central object that owns the `CGContext` being drawn into, the current tool, color, symmetry settings, and undo. All editing operations (`flip`, `rotate`, `outline`, `getColorComponents(at:)`, etc.) go through it.
- `CanvasUIView` / `ZoomableUIView` — the UIKit drawing surface and its zoom wrapper.
- `ZoomableCanvasView` — the SwiftUI wrapper around the canvas (its `configure:` closure is where the app wires `DocumentController` to the views and seeds the drawing context).
- Tools: `PencilTool`, `EraserTool`, `FillTool`, `HighlightTool`, `ShadowTool`, plus move/eyedropper tools (held as properties on `DocumentController`).
- Primitives: `Palette`, `ColorComponents`, `PixelPoint`, `PixelSize`, `ContextDataManager`.

When something looks undefined in this repo, it almost certainly comes from `SpritePencilKit`. Changes to drawing behavior may require changes upstream in that package, not here.

**We own `SpritePencilKit` too** (`github.com/256Arts/SpritePencilKit`) — don't hesitate to edit it when the right fix lives there rather than working around it app-side. Xcode resolves it as a remote SwiftPM dependency, so to make changes locally either point the project at a local checkout (drag the package folder into the project / `File ▸ Add Package Dependencies ▸ Add Local…`) or edit and push the package and bump the pin in `Package.resolved`.

### Editor data flow (`iOS/Editor/EditorView.swift`)

`EditorView` is the heart of the main app and the best file to read first. The pattern:

1. The document is a SwiftUI `FileDocument` (`SpriteImageDocument`) holding raw PNG `Data` — there is no custom file format; sprites are plain PNG/JPEG files managed by `DocumentGroup` / the system document browser.
2. On appear, `EditorView` decodes `document.data` into a `CGContext` and hands that context to `documentController`.
3. The user draws via the kit's `CanvasUIView`, mutating the context in place.
4. On `.drawingDidChange` / `.didEndUsingTool` events, `refreshDocumentDataFromContext()` re-encodes the context to PNG and writes it back to `document.data` (inside a `Task` to avoid mutating during a view update).

SwiftUI decides a document is dirty purely from undo actions registered on the document's `UndoManager`. The **Autosave** setting (`UserDefaults.Key.autosaveEnabled`, on by default) exploits that: when off, `EditorView` points `documentController.undoManager` at a private `UndoManager` instead, so the framework never sees a change and never writes the file. The file is then written once, on close: with edits pending the system close button is swapped for a look-alike that prompts Save/Discard first, and Save calls `SpriteImageDocument.saveNow(image:)`, which writes through `configuration.makeFileCoordinator()`. The editor is otherwise identical in both modes. The two managers hold separate histories and `UndoManager` can't hand actions between them, so flipping the setting mid-document starts a fresh undo stack — when the stack it would leave behind isn't empty, `EditorView` asks first (in the Settings sheet) and puts the toggle back if the person cancels.

Because the private manager is invisible to the responder chain, UIKit's own ⌘Z and shake-to-undo find nothing to undo while Autosave is off. The editor stands in for them **in that mode only** (leaving the system in charge the rest of the time): the toolbar Undo/Redo buttons claim the ⌘Z / ⇧⌘Z shortcuts, and `ShakeDetector` (`iOS/Editor/ShakeDetector.swift`, an invisible first responder) reports shakes so the editor can offer its own undo alert. Both route to `documentController.undo()`/`redo()`, which work against whichever manager is live.

Tool selection, brush width, dither (checkered) mode, symmetry, and palette/color are all driven from SwiftUI state and pushed imperatively onto `documentController` / `canvasRef`. The bottom bar (`ToolSelectionBar`, `ToolOptionsView`) and the trailing `inspector` (`PaletteCollectionView`) are the main controls.

### Palettes

`Palette` is a `SpritePencilKit` type. `PaletteStore` (`iOS/Models/PaletteStore.swift`, `@MainActor @Observable` singleton) owns the catalog, combining three sources in `allPalettes`:

- **User palettes** — PNG files in `Documents/Palettes/`, loaded at launch; order persisted by name in `UserDefaults.Key.userPaletteOrder`.
- **Handpicked palettes** — shipped by **PaletteKit** (`Palette.handpicked()`), which owns the palette PNGs, the seasonal by-date rotation, and Building Bricks. The app bundles no palette images of its own.
- **Built-in special palettes** — `Palette.sp16`, `.rrggbb`, etc., defined in the kit.

A palette image encodes one color per pixel. Lospec palettes are imported via the `lospec-palette://` URL scheme (`AppCoordinator.openLospecURL` → `Palette.lospec(_:)`).

**`PaletteKit` is the second package** (`github.com/256Arts/PaletteKit`, a remote SwiftPM dependency like the kit; local checkout at `/Volumes/Kingston/GitHub/PaletteKit`): the shared, storage-agnostic palette model used by Sprite Pencil, Palette 3D, and Sprite Catalog. It stores colors as perceptual Lab/LCH fractions rather than bytes. Both modules spell a palette `Palette`, so **`iOS/Models/PaletteBridge.swift` is the only file that imports both** — it qualifies each side and hands the rest of the app plain `SpritePencilKit` types. Put any new PaletteKit interop there rather than importing PaletteKit elsewhere.

### App entry & URL handling

`iOS/SpritePencilApp.swift` defines the `@main` `App`, two `DocumentGroup` scenes (one with a launch/template-picker scene for non-macOS, one plain), and `AppCoordinator`, which handles incoming URLs and `NSUserActivity`: custom `spritepencil://` schemes, App Store events, app-group sprite imports, and Lospec palette imports.

**App Store in-app events** open the universal link `https://www.256arts.com/spritepencil/appstoreevent`, with two optional query items: `title` (plain display text shown verbatim, not a localization key) and `destination` (one of the allowlisted screen ids below). Parsed by `AppStoreEventLink` (`iOS/Models/AppStoreEventLink.swift`, covered by `SpritePencilTests/AppStoreEventLinkTests.swift`) and consumed in `AppCoordinator.handleIncoming`, which shows the existing "Event Intro" alert — with `title` reused above the generic intro text when present — and opens the destination on "OK" in either the document launch scene or the active editor, without creating a document. A bare link, an unknown `destination`, or any other URL falls back to the generic intro with no routing; visiting the link never mutates data. Scheduler-facing destination ids: `settings`, `palettes`, `help`. Example: `https://www.256arts.com/spritepencil/appstoreevent?title=New%20Tools&destination=palettes`.

### Shared code

`Shared/` holds code compiled into multiple targets — notably `Shared/Editor/PaletteCollectionView.swift` (the SwiftUI palette grid + its `PaletteCollectionController`), used by both the main app's inspector and the Messages extension.

## Conventions

- **Swift 5, SwiftUI-first.** Newer code uses the Observation framework (`@Observable`) rather than `ObservableObject`. UIKit is used only where the kit requires it (the canvas).
- **`@AppStorage` + `UserDefaults.Key`** — user settings are string keys centralized in `iOS/Models/UserDefaults.swift`; read them via the `UserDefaults.Key.*` constants rather than raw strings.
- **Commented-out code is intentional history.** Several files (e.g. `AppCoordinator.importSpriteFromAppGroup`, the `eventPublisher` wiring in `EditorView.init`) carry commented blocks from an in-progress refactor away from the old `UIDocument`/`CanvasUIView`-owns-everything design toward the SwiftUI `DocumentGroup` + `ZoomableCanvasView` architecture. Don't assume they're dead; check the surrounding refactor intent before deleting.

## Backlog

TODO items for this app live in the shared Apple Reminders lists `Dev Ready` (approved work), `Dev Ideas` (proposals), and `Dev Testing` (manual QA), tagged `[Sprite Pencil]` — see the `dev-backlog` skill for conventions and scripts. There is no backlog or QA file in this repo. Items are often terse shorthand: treat them as candidate work, not a spec, and clarify cryptic ones with the user before acting.
