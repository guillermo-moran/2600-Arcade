# Developer notes

Build details, emulator internals, and the cabinet implementation. Return to the [project README](../README.md).

## Run in Xcode

Open `DuoArcade.xcodeproj`, select **DuoArcade**, choose **iPhone Duo** or an iPhone simulator, and press Run. Xcode 27.2 is required to compile the Duo hinge integration; the app deploys to iOS 17 and later. For a physical device, select your signing team in Signing & Capabilities.

The app opens to the cabinet with a cartridge carousel centered inside the upper emulator display. The selected item is large and fully visible; its previous and next neighbors are dimmed and half cropped at the screen edges. The carousel contains Import, saved games, and Settings.

Move the joystick left or right to cycle through the carousel. A nudge moves once; holding the stick repeats after a short delay. Selection wraps at both ends. A face button or SELECT activates the centered item. START on a ROM opens its cartridge menu. START on Import or Settings opens the highlighted item directly. In the cartridge menu, Start resumes the newest valid checkpoint or starts fresh. Load save state lists the selected ROM’s manual save and autosave by date, newest first. Delete ROM asks for confirmation with Cancel selected and keeps the original file and content-addressed saves. Touch and accessibility navigation are also supported.

Choose Import and pick an `.a26`, `.bin`, `.zip`, or `.rar` file from Files. The importer decompresses selected ROM entries off the main actor, checks each inner filename and size, then validates the ROM bytes with Stella before publishing the updated library. ROMs must be between 2 KB and 512 KB unpacked. An archive may contain up to 64 MB of ROM data. The library centers the last imported game. Imported cartridges are copied into the app's Documents/Cartridges directory with an atomic JSON library index and remain available after relaunch. During gameplay, START opens the pause menu; choose Game library to return to the carousel.

Use the development launch argument `--atari-diagnostic` to execute an original 4K Atari cartridge. It shows color bars; the joystick changes playfield colors, and holding FIRE changes the background to white and plays a tone. No commercial games are included.

## Controls

| Cabinet control | Atari function |
| --- | --- |
| Joystick | Player 1 directions, including diagonals |
| A / B / X / Y, held | Player 1 FIRE |
| SELECT | Atari console SELECT switch |
| START / PAUSE | Open the pause menu; press again to resume |

SELECT is the Atari console SELECT switch. Reset is an on-screen action in the pause menu, not a face-button shortcut. Settings are available from the cartridge carousel. All four fire buttons can be held simultaneously; releasing one does not cancel the other. Opening the game library, importing a cartridge, opening help or settings, or leaving the app pauses emulation and releases inputs. START opens the reusable retro pause menu inside the emulator display, with Resume, Reset, Save, Load, Settings, and Game library actions. A/X select, B/Y resume, and joystick up/down chooses an action. Reset actions do not repeat when holding a direction.

## Duo and iPhone layout

Content at least 600 pt wide uses the two-panel Duo cabinet. Smaller content uses the compact portrait cabinet, including a shorter-screen layout for iPhone SE. On iOS 27.1+, native `UIHingeInteraction` updates select the Duo posture. The open Duo lays out the cabinet along the tall axis and rotates it to keep the emulator on the same physical half as the scene turns. In the landscape-right device pose, the emulator is on the left and the control deck is on the right. Native presentations use the same rotation and bounds. The closed outer display retains its landscape lid design. Ordinary iPhones remain portrait-only. iPad support provides a large-canvas preview of the cabinet.

SwiftUI previews at the bottom of `CabinetView.swift` cover iPhone portrait, iPhone SE portrait, Duo unfolded, and the closed Duo lid.

## Emulator implementation

- `AtariBridge.cpp` implements the libretro frontend: core configuration, safe ROM loading, digital input, RGB565/1555/XRGB8888 video conversion, and interleaved stereo audio.
- `AtariEmulator.swift` provides a display-link scheduler that respects the core's current NTSC/PAL frame rate, copies video into immutable CGImages, and sends stereo samples through a bounded AVAudioEngine queue. Pause flushes audio and button state; long UI stalls cannot create unlimited catch-up work.
- The entire Stella source snapshot is vendored and built by Xcode. Xcode resolves the pinned LibArchive Swift package for archive import.
- This first frontend provides one player's digital joystick. Paddle, driving, keypad, second-player UI, and MovieCart streaming are not implemented. Ordinary joystick-controlled games are the intended scope; individual cartridge compatibility still needs game testing.
- The app/frontend is licensed under GPL-2.0-only; see `License.txt` and `COPYRIGHT.txt`. Stella is statically linked, with its original grants preserved. Credits, permission notices, and the Source code repository button are available under Settings → Licenses + source. See `THIRD_PARTY_NOTICES.md` for distribution details.

## Saved progress

Each ROM has one manual checkpoint and a separate autosave in `Documents/Cartridges/SaveStates`. States are keyed by the ROM's SHA-256 fingerprint, so duplicate imports of the same ROM share progress while different ROMs remain isolated. Files are written atomically and include a format/core revision, payload checksum, frame count, and a preview frame. Invalid or incompatible files are rejected before loading; the bridge also keeps a rollback snapshot during core restoration.

While playing, press START to open the pause menu, then use touch or the joystick and A/X to choose **Save state**, **Load state**, or **Resume game**. These actions are also available in Settings. Load stays disabled until a manual checkpoint exists. Saving again replaces the manual checkpoint; autosaving never overwrites it. Loading resumes the restored game.

Pausing, entering the library, switching games, closing Duo, and resigning the active app scene pause emulation and autosave progress. Selecting an imported game restores its newest valid automatic or manual checkpoint, including after an app relaunch. An unexpected process kill before a pause/background transition can only recover the last checkpoint. Core display/audio preferences remain global settings, independent of the saved machine state. The current core does not expose cartridge battery RAM; persistent progress is provided through these states.

## Verify

```sh
# Native simulator build
xcodebuild -project DuoArcade.xcodeproj -scheme DuoArcade \
  -sdk iphonesimulator -configuration Debug \
  -derivedDataPath /tmp/DuoArcade-build CODE_SIGNING_ALLOWED=NO build

# iOS tests: substitute your simulator ID
xcodebuild -project DuoArcade.xcodeproj -scheme DuoArcade \
  -destination 'platform=iOS Simulator,id=YOUR-SIMULATOR-ID' \
  -derivedDataPath /tmp/DuoArcade-build CODE_SIGNING_ALLOWED=NO \
  -parallel-testing-enabled NO test

# Host smoke test of the exact core + bridge sources
python3 Scripts/test-emulator.py

# Rebuild the original diagnostic ROM
python3 Scripts/make-diagnostic-rom.py
```

The host tests cover video/audio generation, directional and fire input, release behavior, malformed size rejection, repeated load/unload, and shutdown/reinitialization. Native iOS tests cover import validation, persisted library reopening, deterministic frame-clock advancement, and pause/resume.

To launch the bundled diagnostic automatically during development, add `--atari-diagnostic` to the scheme's launch arguments.

## Core settings

Select **Settings** in the carousel with the joystick and any cabinet button. The settings pane opens inside the upper emulator display; the cabinet stays visible. The pane uses the reusable retro arcade menu. Move the joystick up/down to select a highlighted row and left/right to change its value. Hold a direction to repeat. A/X cycle values or activate actions. B/Y, SELECT, and START return to the previous menu (the pause menu when Settings was opened there, or the library when opened from the carousel). Disabled settings are skipped, and the list automatically scrolls to keep the highlight visible. Touch controls remain available. Adjustable options include:

- Color palette: Standard or Z26.
- Frame blending: Off, Simple, or four ghosting strengths.
- Color depth: 16-bit or 24-bit (applies when the next cartridge is opened).
- Audio smoothing and filter strength.
- Digital paddle sensitivity for paddle games controlled with the cabinet joystick.

Choices and descriptions come from the bundled core's option definitions. Options for analog-only controllers and Stelladaptor hardware are not exposed because this frontend does not provide those inputs. Preferences are saved atomically in `Documents/Cartridges/core-settings.json`; palette, blending, audio, and sensitivity updates reach Stella on the next emulated frame. Changing color depth marks a pending reload and does not automatically restart the current game. **Restore Core Defaults** persists the app's defaults, including its existing 24-bit color default.

Select **Back / Exit** with the joystick and press A/X to return to the previous menu. Up from the first row wraps directly to Back / Exit. The header BACK button and B/Y, SELECT, and START remain shortcuts. The joystick does not change games behind the settings pane. A debug launch argument, `--core-settings`, opens this pane directly for visual QA.

## Reusable arcade menus

`DuoArcade/UI/RetroMenuPanel.swift` provides three reusable pieces:

- `RetroMenuRow` and `RetroMenuSection`: data-only descriptions with labels, values, enabled state, and help text.
- `RetroMenuController`: focus, dominant-axis joystick navigation, disabled-row skipping, held-direction repeat, and activation/adjustment callbacks.
- `RetroMenuPanel`: the retro header, highlighted rows, touch controls, automatic focus scrolling, and cabinet-button legend.

The component does not depend on Stella. `ArcadeModel` supplies the Atari setting rows and translates callbacks into persisted core options; future flows can supply their own sections and actions. Up/down wraps through enabled rows. Left/right clamps setting values at their limits; A cycles through values and wraps. Restore Defaults is an action activated by A, not by holding a direction.

## Joystick posture

The resting ball and shaft are centered on ordinary iPhones and on a fully open Duo. `UIHingeInteraction` reports live hinge status; only `.partiallyOpen` enables the away-from-player resting tilt. A fully open or closed hinge restores the centered pose, with a short visual transition. Transient missing-hinge updates preserve the last known Duo posture. Drag input is added on top of the resting pose in both cases.

The arcade buttons use the same hinge posture. Fully open Duo and ordinary iPhones show concentric, straight-on button caps with centered shadows and press feedback. A partially folded Duo restores directional depth, a slight perspective tilt, and downward press travel. SELECT/START shading also follows the hinge posture.

Both button postures share the same glossy, domed finish: a metallic mounting ring, colored sidewall, broad reflection, and bright specular glint. Only the hinge-driven perspective, shadow offset, and press travel change with posture; the straight-on finish keeps its skeuomorphic depth.

The flat Duo uses the exact SE button material at a 46-point reference diameter, uniformly scaled to the larger controls. This keeps cap-to-rim proportions, highlights, stroke widths, and shadows consistent rather than changing their relative sizes on Duo. The partially folded posture retains its existing rendering.

On ordinary iPhones, the cabinet fills the available portrait layout without an app header, mute/help toolbar buttons, or footer. The reclaimed space is allocated to the display and control deck.

The Duo display uses the same narrow side bezels as the regular iPhone layout: 17-point decorative strips, 6-point spacing, and 7-point horizontal padding. Side slogans are removed; the stripes and pixel icons remain. The app background extends behind the top and bottom safe areas in black.

## Cabinet palette

Only the cabinet decoration and printed lettering use muted Atari-era colors: burnt orange `#B96F50`, ochre `#C2A66A`, dusty teal `#638A89`, and warm cream `#E7DCC5`. The trim has its own `CabinetTrim` palette. The glossy buttons, joystick, emulator screen, settings UI, and native app accent keep their existing colors. Cartridge video still uses the core palette chosen in Settings.

## License and corresponding source

`License.txt` is the unmodified GPLv2 text obtained from the Free Software
Foundation. `COPYRIGHT.txt` applies that license to this project's original
code and artwork, with the documented third-party and CC0 exceptions.
`ThirdPartyNotices.txt` preserves the additional upstream copyright and
permission blocks, including RSA's MD5 attribution and libretro-common notices.

The app bundles the license texts and notices only; source code is not embedded.
**Settings → Licenses + source** provides the disclosures and a **Source code**
button for the application GitHub repository. Set
`ArcadeLinks.sourceCodeRepository` once its URL is provided; until then the
button is disabled. Before distributing a binary, make its complete matching
application/core source and build scripts available separately under GPLv2;
see `THIRD_PARTY_NOTICES.md`.

Regenerate the bundled notices after updating vendored code:

```sh
python3 Scripts/generate-license-notices.py
```

## Native presentations and lid display power

`ArcadeRootView` owns the shared `ArcadeModel`. The cabinet observes that model,
and `ArcadeNativePresentations` bridges presentation state to a UIKit presenter.
`ArcadeCabinetModal` hosts the Files picker and other native flows using the
cabinet’s size and rotation. Presenting over the full window keeps the cabinet
in the view hierarchy. Import completion updates the library and cancellation
returns to the cabinet.

On an active, closed Duo, the app disables the idle timer to keep the lid view
awake. It also keeps the display awake while an enabled camera lid accessory is
available and capturing. It restores the normal timer when the main scene
becomes inactive/backgrounded or neither lid mode is active. Ordinary iPhones
retain their usual idle behavior.

**Settings → Camera-powered lid** is an opt-in Duo-only setting on iOS 27.1+,
off by default. An in-screen arcade disclosure precedes the system camera
permission prompt. It uses `RetroMenuPanel` with scrollable explanatory text and
pinned Enable/Cancel actions, so it shares the cabinet's orientation and cannot
be clipped by a system popover. The joystick chooses an action, A/X selects,
and B/Y, SELECT, START, or Back cancels. Cancel is initially selected; underlying
settings stay unchanged until the confirmation is dismissed. The
camera indicator is visible and the active capture session increases battery
use. The capture session runs only while the main Duo scene is open, active,
and full screen. Disabling the option, closing Duo, or leaving the app releases
the camera; reopening/foregrounding resumes it if the preference remains on.
Denied permission or a failed camera start turns the option off and shows a
status in the menu's help text.

The full-screen check converts the main scene's bounds into the display's fixed
coordinate space and compares them to the display bounds. It accepts either
interface orientation and rejects split/resized scenes. Do not use
`UIWindowScene.isFullScreen` here: that property is supported only on Mac
Catalyst and prevents camera startup on iOS. The native Duo runtime test checks
that a real open, active, full-size iOS scene reaches the camera-start path.

`CameraLidDisplay.swift` serializes capture transitions away from the main
thread. It installs only a video input and a discard-only video output: no
microphone, sample-buffer consumer, recorder, file writer, or network upload.
The persisted preference never starts capture until the main scene is eligible.
`ArcadeHostingController` registers `UISceneAccessory.cameraCapture`, whose
separate `CameraLidSceneDelegate` displays only `ClosedConsoleView`. That scene
does not take the main scene's key-window focus or update its orientation,
emulation, or app-phase state. Legacy main-scene migration skips accessory
roles. No camera preview or gameplay is sent to the lid.

iOS requires an active capture session even for static companion artwork and
decides when the accessory is available. This is not a background or system
Always-On Display feature. The simulator may lack a usable camera; permission,
start failures, lifecycle transitions, preference persistence, rapid disable,
and scene routing are covered with an injected camera session in native tests.
See [Apple's scene accessory guidance](https://developer.apple.com/videos/play/tech-talks/111464/).

The debug argument `--camera-lid-consent-preview` opens only the arcade
disclosure for visual QA. It does not grant permission or start a camera.
