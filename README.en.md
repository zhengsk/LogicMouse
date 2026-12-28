# LogicMouse

[简体中文](README.md) | English

A lightweight macOS configurator for the Logitech G502 X (wired) and MX Master 3 (Bluetooth), built to replace G HUB and Logi Options+. The interface is available in English and Simplified Chinese.

- **G502 X**: button mappings, macros, DPI and report rate are written to the mouse's onboard memory, and the mouse runs them itself. Once set, they keep working after you quit the app or plug the mouse into another computer.
- **MX Master 3**: this mouse can't store button settings, so LogicMouse performs the actions in the background and needs to stay in the menu bar.

![Button settings](docs/en/buttons.png)

## Why LogicMouse

I used to configure my G502 X with Logitech's own G HUB. It is far too big for the job, and on my Mac it was also unreliable: my custom buttons kept dropping out. All I wanted was to remap a few buttons, so I wrote LogicMouse.

- **Small**: the download is about 3 MB, and the installed app is about 8 MB.
- **Settings live in the mouse**: on the G502 X, buttons, macros and DPI don't depend on a background process, so they still work after you quit the app.
- **Made for the Mac**: a native macOS app, with everyday actions such as Copy, Mission Control and switching desktops ready to assign.
- **No network access**: there is no account, and your data stays on your Mac.
- **Hard to break**: it backs up the G502 X on first connection, verifies every write, and can restore at any time. Changes to the MX Master 3 are temporary and are undone when you quit.
- **Open source**: MIT licensed, and all the code is here.

It supports only two mice, and it has no equivalent of the official apps' cloud profiles or game integrations. If you need those, or you have a different model, stay with the official software.

## Supported mice

| Model | Status |
| --- | --- |
| G502 X, wired (USB `046d:c099`) | ✅ Supported |
| MX Master 3 over Bluetooth (`046d:b023`) | ✅ Buttons, DPI and per-app profiles (since 1.2) |
| MX Master 3 with a Unifying receiver | ❌ Not supported, use Bluetooth instead |
| MX Master 3S, G502 X LIGHTSPEED, G502 X PLUS, older G502 models, anything else | ❌ Not supported |

The app only looks for those two IDs. For the G502 X, it also checks the format of the onboard memory and refuses to write if it doesn't match.

### Want your mouse supported?

If you have another Logitech mouse, LogicMouse can check it for you:

1. Connect the mouse with a USB cable or Bluetooth, not a wireless receiver, and quit G HUB or Logi Options+. Disconnect any supported mouse first.
2. Open LogicMouse. On the “No supported mouse found” screen, click “Check My Mouse…”.
3. Click “Copy and Open GitHub”, paste the report into the issue, and add the model name.

Whether a mouse can be supported depends on the result, and someone with the actual mouse will need to help test it.

The check only reads the model, feature list, memory format and factory profiles. It never writes to the mouse. The report doesn't include the serial number or any buttons and macros you have set, so it is safe to post publicly.

If you build from source, `swift run lmctl probe` gives the same report. Quit LogicMouse first, and turn on Terminal under Input Monitoring.

## Features

These are the G502 X features. For the MX Master 3, see [its own section](#mx-master-3).

- **Buttons**: configure both the normal and G-Shift layers. Search for an action, drag one onto the picture of the mouse, or record a shortcut.
- **Macros**: record keys, insert delays and type text. Run once per press, or repeat while held. Up to 10 macros.
- **Per-app profiles**: switch profiles automatically when you switch to a chosen app.
- **DPI and report rate**: five DPI stages, with an on-screen notice when the DPI or profile changes.
- **Open or run**: use a mouse button to open an app or website, or to run a shortcut or Terminal command.
- **Backup and restore**: automatic backup on first connection, plus manual export and import.

## Installation

Requires macOS 15 or later. Runs on Apple silicon and Intel.

1. Download `LogicMouse-<version>.dmg` from [Releases](https://github.com/zhengsk/LogicMouse/releases/latest).
2. Open it and drag LogicMouse to Applications.
3. Open LogicMouse and, when asked, turn it on in System Settings → Privacy & Security → Input Monitoring. The app needs this permission to communicate with the mouse.
4. For the MX Master 3, also turn it on under Privacy & Security → Accessibility, so the app can send shortcuts for you. The G502 X doesn't need this.

The installer is notarized by Apple.

Quit G HUB or Logi Options+ before using LogicMouse, so that the two apps don't write to the mouse at the same time.

## Usage

LogicMouse lives in the menu bar. Click its mouse icon and choose “Open Settings Window…”. If both mice are connected, switch between them at the top left of the window.

The interface follows your system language. To choose one yourself, use “语言 / Language” in the menu bar menu. The change takes effect after the app reopens.

### Buttons

1. Pick a profile on the left. The blue checkmark shows the one the mouse is using. Click another profile's circle to switch to it.
2. Click a button in the picture, or press it on the mouse (except the left and right buttons).
3. Choose what it should do under “Actions”, or drag an action onto the button in the picture.

Changes are written automatically after about a second. “Saved to mouse” in the top-right corner means it's done.

For a shortcut that isn't in the action library, go to “Custom” and click “Record Shortcut…”.

**G-Shift** works like a Shift key on the mouse. Assign “G-Shift” to one button, then switch to the “Holding G-Shift” layer to give the other buttons a second function.

### Macros

![Editing a macro](docs/en/macro.png)

1. Select a button, open “Macros”, and start from a template or “Blank Macro”.
2. Click “Record Keys” and press the keys in order, or use “Add Step” to insert delays, text and actions. Drag steps to reorder them.
3. Choose “Press to run once” or “Repeat while held”.
4. Click “Save and Assign to …” to write the macro to the mouse and assign it to the selected button.

Typed text can only contain English letters, digits and symbols. The mouse is imitating a keyboard, so switch to an English input source before running the macro.

### Per-app profiles

Click “Add Profile for App…” at the bottom left, or “Use for App…” inside a profile, then choose an app. Switching to that app activates the profile, and all other apps use the default one.

The mouse stores up to 5 profiles. Several apps can share one.

### DPI and report rate

![DPI and report rate](docs/en/dpi.png)

Drag the sliders to set the five stages, and click the dot next to a stage to switch to it immediately. The current DPI is always shown at the top of the window.

### MX Master 3

![MX Master 3 button settings](docs/en/mx-master-3.png)

- **Buttons**: the wheel click, both side buttons, the thumb gesture button and the mode button behind the wheel can all be changed. Use the action library, record a shortcut, open an app or website, or run a shortcut or Terminal command. Buttons you don't set keep their original functions.
- **DPI**: 200–4000, set with a slider.
- **Per-app profiles**: click “Add Profile for App…” at the bottom left. A new profile starts as a copy of the default one, and you can then change it separately.

These settings are stored on your Mac, separately from the G502 X. LogicMouse performs the button actions, so keep it in the menu bar. Turning on “Open at Login” is recommended. When you quit the app, the buttons and DPI go back to normal.

Gestures (holding the thumb button while moving the mouse), the thumb wheel, macros, and wheel resistance or scroll speed settings are not supported yet.

### Backup and restore (G502 X)

Click the drive icon in the top-right corner to back up the mouse, restore from a backup, or return to the state the mouse was in when it was first connected.

[`Examples/mac-layout.json`](Examples/mac-layout.json) is a sample Mac layout. Import it with “Restore from Backup…”, then switch to “Profile 2”. Importing overwrites every profile on the mouse, so back up first.

If you see “The settings in the mouse differ from those saved on this Mac”, you have connected a different mouse, or another app has changed this one. You can write the settings saved on this Mac, or keep what is on the mouse.

### What needs the app running

For the G502 X:

| Works after quitting the app | Needs the app in the menu bar |
| --- | --- |
| Buttons, shortcuts, G-Shift | Per-app profile switching |
| Macros | Opening apps or websites, running shortcuts or Terminal commands |
| DPI, report rate | On-screen notices when the DPI or profile changes |

Everything you set for the MX Master 3 needs the app in the menu bar.

## Known issues

- Tested only on an Apple silicon Mac running macOS 26, with two wired G502 X mice and one MX Master 3 over Bluetooth. The Intel version has not been tested on a real Intel Mac.
- Macros are read back and verified after writing, but running them from the physical buttons still needs more testing.
- The app crashed once while a macro was being edited, and the cause is still unknown. If it happens to you, please open an issue and attach the crash report from `~/Library/Logs/DiagnosticReports/`.
- While the screen is locked or a password is being entered, macOS doesn't let apps access the mouse. Changes are written automatically once access returns.

## Data safety

- Every write is read back and compared. Content the app doesn't recognize, such as G HUB macros, is left as it is.
- The app refuses to write a G502 X profile whose normal layer has no left click, so you can't lock yourself out.
- Data is stored only on your Mac, in `~/Library/Application Support/LogicMouse/`, and the app doesn't access the network. `original-backup-<serial>.json` holds what each mouse contained when first connected, and `backups/` holds the automatic backups made before the mouse is overwritten.

## Command-line tool

The installer doesn't include the command-line tool. Build it yourself, and you'll find it at `build/lmctl`. It can't talk to the mouse at the same time as LogicMouse, so quit the app first. Its output is in Chinese, except for `probe`, which is bilingual.

| Command | Purpose |
| --- | --- |
| `lmctl info` | Show all onboard profiles |
| `lmctl probe` | Read-only check of connected Logitech devices, to see whether they can be supported |
| `lmctl sectors` | List the state of each sector |
| `lmctl dump <sector>` | Show a sector in hexadecimal |
| `lmctl backup <file>` | Back up |
| `lmctl restore <file>` | Restore |
| `lmctl selftest` | Test writing on a disabled profile, then restore it |

## Development

- `Sources/LogicMouseCore`: HID++ 2.0 communication, encoding and decoding of profiles and macros, action catalog
- `Sources/LogicMouse`: menu bar app and settings window (SwiftUI)
- `Sources/lmctl`: command-line tool
- `Resources`: English translation. Interface text is written in Chinese in the code; add the English for new text to `en.lproj/Localizable.strings`

Building requires Xcode with Swift 6:

```bash
git clone https://github.com/zhengsk/LogicMouse.git
cd LogicMouse
scripts/build-app.sh   # creates build/LogicMouse.app and build/lmctl
swift test
```

The build script signs with a developer certificate from your keychain, or the one given in `SIGN_ID`. Without a certificate it uses an ad hoc signature, and you may have to grant Input Monitoring again after each rebuild.

`scripts/make-dmg.sh` creates the signed and notarized installer. It needs a Developer ID certificate and notarization credentials. See the top of the script for details.

You can look at the interface without a mouse. This opens the window with sample data (debug builds only):

```bash
swift build && .build/debug/LogicMouse --demo Examples/mac-layout.json
```

Add `--demo-mx` to show the MX Master 3 page as well.

## License

[MIT](LICENSE)

This is an independent third-party project. It is not affiliated with or endorsed by Logitech. Logitech, G HUB, Logi Options+, G502 and MX Master are trademarks of their respective owners. The app rewrites the onboard memory of the G502 X. Use it at your own risk.
