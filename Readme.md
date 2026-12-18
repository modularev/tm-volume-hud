# TM-OSC-HUD

## Overview

TM-OSC-HUD is a small macOS utility that shows an on-screen volume HUD compatible with RME TotalMix when the main volume changes.

It is useful when using external controllers like the RME ARC USB and TotalMix is running in the background, to get a visual on the current volume.

## Configuration

TM-OSC-HUD runs as a local OSC receiver.

**Default Port:** `9001`  
**Default Address:** `/1/mastervolumeVal`

## Installation

1. Download **TM-OSC-HUD-macOS.zip** from [here](https://nightly.link/modularev/tm-volume-hud/workflows/macos-build/main/TM-OSC-HUD-macOS.zip) (latest build), from [Releases](https://github.com/modularev/tm-volume-hud/releases), or via GitHub [Actions](https://github.com/modularev/tm-volume-hud/actions) (from the Artifacts section). Builds are universal (Apple Silicon and Intel).
1. Unzip and move `TM-OSC-HUD.app` to `/Applications/`
2. Run this command in **Terminal**:

```bash
xattr -cr /Applications/TM-OSC-HUD.app
```

4. Open the app from your Applications folder.

**Security note**: As TM-OSC-HUD is currently unsigned, the command above removes the macOS quarantine flag.

## Setup

1. Open TotalMix.
2. Go to **Options > Mixer Settings...**
3. Open the **OSC** tab.
4. Set the Host **Remote Controller Address** to `127.0.0.1`
5. Set the **Port (outgoing)** to `9001` (or your custom port)
6. Go to **Options** and **Enable OSC Control**.
7. Launch **TM-OSC-HUD**

The HUD will appear automatically when the main volume changes.

### Global OSC (TotalMix FX 2.1 and newer)

With Global OSC, the HUD shows volume changes of **every output**, labelled with its role (Main Out, Speaker B, Phones 1–4) or its TotalMix channel name.

1. In the **OSC** tab, set **Compatibility** to **Global OSC**.
2. Open **Details** and enable **Send changes**.
3. Keep **Port (incoming)** at `7001`, or enter the same port as **TotalMix port** in TM-OSC-HUD's settings.

TM-OSC-HUD asks TotalMix for the output names on launch. Use **Reload** next to *Output names* in the settings after renaming channels while TotalMix was closed.
When Main and Speaker B are linked, only the active monitor is shown.

### Settings

Open **Settings…** from the menu bar icon to change the HUD style, how long it stays on screen, its position (**Move to** a corner or edge, or **Reset** to center it), the ports and the compatibility mode.
While the settings window is in front the HUD stays visible as a live preview, so you can try styles and drag it into place. The rest of the time clicks pass through the HUD to whatever is underneath.
If the screen the HUD was placed on is disconnected, it moves to the main screen, and returns once that screen is connected again.

With Global OSC the HUD also shows **DIM** and **MUTE** when you press those buttons (e.g. on the ARC USB).

| Compatibility | TotalMix setting | Shows |
| --- | --- | --- |
| Global OSC (TotalMix 2.1+) | Global OSC | Every output, with its name |
| Legacy (TotalMix 1.96+) | 1.96 or newer | Main volume only (`/1/mastervolumeVal`) |

The status line in the settings shows which protocol TotalMix is actually sending, so a mismatch is easy to spot.


| Styles                |                             |
| --------------------- | --------------------------- |
| ![pro](img/pro.png)   | ![classic](img/classic.png) |
| ![dark](img/dark.png) | ![light](img/light.png)     |

## Development

Run the tests with **⌘U** in Xcode, or:

```bash
xcodebuild test -project tm-osc-hud.xcodeproj -scheme TM-OSC-HUD -destination 'platform=macOS'
```

The HUD window tests open a real panel for a few seconds.
