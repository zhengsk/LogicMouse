# LogicMouse

[简体中文](README.md) | English

A lightweight macOS configurator for the wired Logitech G502 X, built to replace G HUB.

Button mappings, macros, DPI and report rate are written to the mouse's onboard memory, and the mouse runs them itself. Once set, they keep working after you quit the app or plug the mouse into another computer.

> The app's interface is currently in Chinese only. This guide gives the Chinese label next to each control you need.

![Button settings](docs/buttons.png)

## Why LogicMouse

I used to configure my G502 X with Logitech's own G HUB. It is far too big for the job, and on my Mac it was also unreliable: my custom buttons kept dropping out. All I wanted was to remap a few buttons, so I wrote LogicMouse.

- **Small**: the download is under 3 MB, and the installed app is about 6 MB.
- **Settings live in the mouse**: buttons, macros and DPI don't depend on a background process, so they still work after you quit the app.
- **Made for the Mac**: a native macOS app, with everyday actions such as Copy, Mission Control and switching desktops ready to assign.
- **No network access**: there is no account, and your data stays on your Mac.
- **Hard to break**: it backs up the mouse on first connection, verifies every write, and can restore at any time.
- **Open source**: MIT licensed, and all the code is here.

It supports a single mouse, and it has no equivalent of G HUB's cloud profiles or game integrations. If you need those, or you have a different model, stay with G HUB.

## Supported mice

| Model | Status |
| --- | --- |
| G502 X, wired (USB `046d:c099`) | ✅ Supported |
| G502 X LIGHTSPEED, G502 X PLUS, older G502 models, anything else | ❌ Not supported |

The app only looks for that one USB ID. After connecting, it also checks the format of the onboard memory and refuses to write if it doesn't match.

### Want your mouse supported?

If you have another Logitech G mouse, LogicMouse can check it for you (version 1.1 or later):

1. Connect the mouse with a USB cable, not a wireless receiver, and quit G HUB.
2. Open LogicMouse. On the “没有找到 G502 X” (No G502 X found) screen, click “检测我的鼠标…” (Check My Mouse).
3. Click “复制并前往 GitHub” (Copy and Go to GitHub), paste the report into the issue, and add the model name.

Whether a mouse can be supported depends on the result, and someone with the actual mouse will need to help test it.

The check only reads the model, feature list, memory format and factory profiles. It never writes to the mouse. The report doesn't include the serial number or any buttons and macros you have set, so it is safe to post publicly.

If you build from source, `swift run lmctl probe` gives the same report. The latest code can also check mice connected over Bluetooth. Quit LogicMouse first, and turn on Terminal under Input Monitoring.

## Features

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

The installer is notarized by Apple.

Quit G HUB before using LogicMouse, so that the two apps don't write to the mouse at the same time.

## Usage

LogicMouse lives in the menu bar. Click its mouse icon and choose “打开配置窗口…” (Open Settings Window).

### Buttons

1. Pick a profile on the left. The blue checkmark shows the one the mouse is using. Click another profile's circle to switch to it.
2. Click a button in the picture, or press it on the mouse (except the left and right buttons).
3. Choose what it should do under “动作” (Actions), or drag an action onto the button in the picture.

Changes are written automatically after about a second. “已写入鼠标” (Written to mouse) in the top-right corner means it's done.

For a shortcut that isn't in the action library, go to “自定义” (Custom) and click “录制快捷键…” (Record Shortcut).

**G-Shift** works like a Shift key on the mouse. Assign “G-Shift（按住）” to one button, then switch to the “按住 G-Shift” (Hold G-Shift) layer to give the other buttons a second function.

### Macros

![Editing a macro](docs/macro.png)

1. Select a button, open “宏” (Macros), and start from a template or “空白宏” (Blank Macro).
2. Click “录制按键” (Record Keys) and press the keys in order, or use “添加步骤” (Add Step) to insert delays, text and actions. Drag steps to reorder them.
3. Choose “按一下执行一遍” (Run once per press) or “按住时重复，松开停止” (Repeat while held).
4. Click “保存并设到 …” (Save and Assign to …) to write the macro to the mouse and assign it to the selected button.

Typed text can only contain English letters, digits and symbols. The mouse is imitating a keyboard, so switch to an English input source before running the macro.

### Per-app profiles

Click “为应用添加配置…” (Add Profile for App) at the bottom left, or “用于应用…” (Use for App) inside a profile, then choose an app. Switching to that app activates the profile, and all other apps use the default one.

The mouse stores up to 5 profiles. Several apps can share one.

### DPI and report rate

![DPI and report rate](docs/dpi.png)

Drag the sliders to set the five stages, and click the dot next to a stage to switch to it immediately. The current DPI is always shown at the top of the window.

### Backup and restore

Click the drive icon in the top-right corner to back up the mouse, restore from a backup, or return to the state the mouse was in when it was first connected.

[`Examples/mac-layout.json`](Examples/mac-layout.json) is a sample Mac layout. Import it with “从备份还原…” (Restore from Backup), then switch to “配置 2” (Profile 2). Importing overwrites every profile on the mouse, so back up first.

If you see “鼠标里的设置和这台 Mac 上保存的不一样” (The settings on the mouse differ from those saved on this Mac), you have connected a different mouse, or another app has changed this one. You can write the settings saved on this Mac, or keep what is on the mouse.

### What needs the app running

| Works after quitting the app | Needs the app in the menu bar |
| --- | --- |
| Buttons, shortcuts, G-Shift | Per-app profile switching |
| Macros | Opening apps or websites, running shortcuts or Terminal commands |
| DPI, report rate | On-screen notices when the DPI or profile changes |

## Known issues

- Tested only on an Apple silicon Mac running macOS 26, with two wired G502 X mice. The Intel version has not been tested on a real Intel Mac.
- Macros are read back and verified after writing, but running them from the physical buttons still needs more testing.
- The app crashed once while a macro was being edited, and the cause is still unknown. If it happens to you, please open an issue and attach the crash report from `~/Library/Logs/DiagnosticReports/`.
- While the screen is locked or a password is being entered, macOS doesn't let apps access the mouse. Changes are written automatically once access returns.

## Data safety

- Every write is read back and compared. Content the app doesn't recognize, such as G HUB macros, is left as it is.
- The app refuses to write a profile whose normal layer has no left click, so you can't lock yourself out.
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

## License

[MIT](LICENSE)

This is an independent third-party project. It is not affiliated with or endorsed by Logitech. Logitech, G HUB and G502 are trademarks of their respective owners. The app rewrites the mouse's onboard memory. Use it at your own risk.
