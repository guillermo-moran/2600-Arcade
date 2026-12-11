<div align="center">
  <img src="docs/images/banner.svg" alt="2600 Arcade — A pocketful of arcade" width="900">
  <p><strong>A folding arcade cabinet. Real Atari 2600 emulation. Very shiny buttons.</strong></p>
  <p>SwiftUI · Stella 2014 · iPhone Duo + iPhone · GPLv2</p>
  <p><a href="#screenshots">Take a look</a> · <a href="#press-start">Run it</a> · <a href="#bring-your-own-cartridges">Import games</a> · <a href="docs/DEVELOPMENT.md">Developer notes</a></p>
</div>

2600 Arcade turns your iPhone into a little handheld arcade: textured plastic, muted Atari-era stripes, a glossy red joystick, and four very pressable buttons. Open the Duo and the cabinet comes to life. Close it and you're holding a console lid, complete with an embossed pixel character.

A little inspiration from [this tweet by Josh Dance](https://x.com/JoshDance/status/2097805274761638102), followed by the inevitable thought: *okay, but what if it actually played games?*

## Screenshots

### Open it. Play it.

<table>
  <tr>
    <th align="center">iPhone Duo · Open</th>
    <th align="center">iPhone Duo · Partly folded</th>
    <th align="center">iPhone 18 Pro</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/images/duo-open.png" alt="2600 Arcade on the open iPhone Duo, with the game carousel above its glossy arcade controls" width="270"></td>
    <td align="center"><img src="docs/images/duo-partially-open.png" alt="Partially folded iPhone Duo showing the joystick and buttons with added perspective" width="270"></td>
    <td align="center"><img src="docs/images/iphone-18-pro.png" alt="2600 Arcade in the portrait-only iPhone 18 Pro layout" width="177"></td>
  </tr>
  <tr>
    <td align="center">A screen upstairs. An arcade downstairs.</td>
    <td align="center">A little fold adds perspective.</td>
    <td align="center">The whole cabinet, pocket-sized.</td>
  </tr>
</table>

### Close it. Keep the character.

<p align="center">
  <img src="docs/images/duo-closed.png" alt="Closed iPhone Duo front screen showing the 2600 Arcade lid, embossed pixel character, muted trim, screws, speaker slots, and latch" width="800">
  <br>
  <em>iPhone Duo · Closed front display</em>
</p>

## Small cabinet. Proper emulator.

- **Real Atari 2600 emulation.** The Stella 2014/libretro core runs natively, with video, audio, directions, fire, and console switches.
- **Your own game library.** Import a cartridge once and keep it in a horizontal carousel. Nudge the joystick to browse; press a button to choose.
- **Pick up where you left off.** A manual save slot per game, separate autosaves, and automatic resume when you reopen a game.
- **Settings with arcade controls.** Move through the menu with the joystick. Tweak palettes, frame blending, audio filtering, and more with the cabinet buttons.
- **A cabinet that feels like a cabinet.** Metallic button rims, domed caps, bright reflections, a textured deck, and warm, faded trim.
- **Built around the fold.** The Duo lid has its own landscape design. The open cabinet keeps its screen and controls on fixed physical halves; partially folding the device adds perspective to the controls. The closed lid stays awake while the app is active on that display.
- **An optional companion lid.** On Duo with iOS 27.1+, **Settings → Camera-powered lid** can show the lid artwork on the outer screen while the console is open. It's off by default, with an arcade confirmation you can navigate using the joystick and buttons. iOS requires camera permission and a live camera session for this feature; nothing is recorded or uploaded.
- **Regular iPhones welcome.** A compact portrait layout keeps the same controls and finish, including on smaller phones.

## Press Start

You'll need **Xcode 27.2** to build the Duo hinge integration. The app targets **iOS 17 or later**; native Duo posture handling uses **iOS 27.1+**.

1. Open [`DuoArcade.xcodeproj`](DuoArcade.xcodeproj).
2. Choose the **DuoArcade** scheme.
3. Select **iPhone Duo**, **iPhone 18 Pro**, or another iPhone simulator.
4. Run. For a physical device, set your signing team first.

The Stella core is already vendored in the repository. Xcode fetches the pinned LibArchive package on the first build for ZIP and RAR support.

## Bring your own cartridges

```text
       [ IMPORT ]   [ YOUR GAMES ]   [ SETTINGS ]
                         ▲
               play · START for options
```

Choose **Import** in the library and pick an `.a26`, `.bin`, `.zip`, or `.rar` file from Files. Archives can contain several games in folders. Each regular `.a26` or `.bin` file becomes a cartridge under its own name. Each ROM must be **2 KB–512 KB** unpacked, with up to **64 MB** of ROM data per archive. The last imported game is highlighted and ready to play.

No commercial ROMs are included. There is an original **Duo Color Test** diagnostic cartridge for development: launch with `--atari-diagnostic` to see color bars, change colors with the stick, and hold fire for a white screen and a tone.

## Know your buttons

| Control | During a game |
| :--- | :--- |
| **Joystick** | Player 1 movement, including diagonals |
| **A / B / X / Y** | Hold any face button to fire |
| **SELECT** | Atari SELECT switch |
| **START / PAUSE** | Open the on-screen pause menu; press again to resume |

In the **library**, move left/right to highlight a ROM. Press a face button to play, or press **START** for its cartridge menu. **Start** resumes the newest saved state or starts a new game. **Load save state** lets you choose a dated autosave or manual save. **Delete ROM** asks for confirmation and removes the imported copy. Your source file and saved states are kept. In **Settings**, up/down moves between rows, left/right changes values, and **A/X** select. **B/Y** go back. **SELECT**, **START**, and **Back / Exit** also return to the previous menu. Touch controls work too.

### Save the good run

Press **START / PAUSE** during a game for **Resume game**, **Reset game**, **Save state**, **Load state**, **Settings**, and **Game library**. Choose an on-screen action by touch or use the joystick and **A/X**; **B/Y** resume without resetting. Reset is available only in this menu.

Saved progress works as follows:

| Action | What it keeps |
| :--- | :--- |
| **Save state** | One manual checkpoint for that game. Save again to replace it. |
| **Load state** | Restores the manual checkpoint and resumes play. |
| **Resume game** | Continues the current session. |

Pausing, leaving a game, closing the Duo, or backgrounding the app also creates a separate autosave. Selecting a game restores its latest valid checkpoint—even after relaunch. Autosaves don't overwrite your manual slot.

## Under the cabinet

The UI is SwiftUI. A small C++ libretro bridge connects Stella to the frame scheduler, audio engine, input controls, and save-state storage. The settings interface uses a reusable arcade menu controller and view.

The current frontend focuses on **one-player joystick games**. Driving controllers, keypads, second-player controls, and MovieCart streaming aren't implemented; cartridge compatibility still depends on the game. The cabinet can also feed digital directions into supported paddle games.

For build commands, tests, core settings, save formats, and layout details, see the [developer notes](docs/DEVELOPMENT.md).

<details>
<summary><strong>Build and test from the terminal</strong></summary>

```sh
xcodebuild -project DuoArcade.xcodeproj -scheme DuoArcade \
  -sdk iphonesimulator -configuration Debug \
  -derivedDataPath /tmp/DuoArcade-build CODE_SIGNING_ALLOWED=NO build

# Replace YOUR-SIMULATOR-ID with a device from xcrun simctl list devices.
xcodebuild -project DuoArcade.xcodeproj -scheme DuoArcade \
  -destination 'platform=iOS Simulator,id=YOUR-SIMULATOR-ID' \
  -derivedDataPath /tmp/DuoArcade-build CODE_SIGNING_ALLOWED=NO test

python3 Scripts/test-emulator.py
```

Native tests cover imports, library persistence, input/menu behavior, frame timing, saved-state restoration, per-game isolation, damaged saves, and licensing navigation. The Duo runtime layout check runs on an open Duo simulator.

</details>

## Credits & license

Powered by [Stella 2014 / libretro](https://github.com/libretro/stella2014-libretro), pinned to `7d1361e407e63f29e52892655069e5fb4096e691`. Thanks to Bradford W. Mott, Stephen Anthony, the Stella Team, and libretro contributors for the emulator behind the cabinet.

The original app/frontend is **GPL-2.0-only**. See [License.txt](License.txt), [COPYRIGHT.txt](COPYRIGHT.txt), and the [third-party disclosures](THIRD_PARTY_NOTICES.md). Upstream notices and per-file grants are preserved. Duo Color Test is separately released under **CC0 1.0**.

License texts and notices are available in **Settings → Licenses + source**. Source code is **not bundled in the app**. The **Source code** repository button is waiting for its GitHub URL; binary releases need matching corresponding source provided separately.
