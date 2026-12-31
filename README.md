<p align="center">
  <img src="MPC%20UI%20Studio/Assets.xcassets/AppIcon.appiconset/icon_256x256@1x.png" alt="Plugin Studio icon" width="128">
</p>

<h1 align="center">Plugin Studio</h1>

<p align="center">
  Make Akai MPC plugins that look good on the MPC's touch screen.
</p>

Plugin Studio is a macOS app for building MPC plugins and designing their touch-screen skins. An AI agent creates and builds the plugin with the official SDKs. The Studio editor then lets you lay out, restyle and try out the controls, and Build tests, validates and installs the result.

> 🎨 **More styles:** sixteen ready-made control styles, from Neon Tube and Phosphor CRT to Walnut Mono Synth and Drum Machine Grey, are available in **[Plugin Studio Styles](https://github.com/Daxmatic/PluginStudio-Styles)**. See [More styles](#more-styles).

> 🧪 **Beta.** Plugin Studio is still in active development. It works, and I use it on my own MPC, but you will probably run into bugs. Please [report them](#report-a-bug) — that helps the most.

> Plugin Studio is an independent project. It is not affiliated with, endorsed by or sponsored by inMusic Brands, Inc. or Akai Professional. See [NOTICE](NOTICE).

## Download

Get the latest `Plugin-Studio-<version>.dmg` from **[Releases](https://github.com/Daxmatic/PluginStudio/releases)**. Open it and drag **Plugin Studio** to **Applications**.

- The app is signed with a Developer ID and notarized by Apple, so it opens without security warnings.
- Needs a Mac with Apple silicon and macOS 27.2 or later (see [Requirements](#requirements)).
- To check the download, compare `shasum -a 256 Plugin-Studio-<version>.dmg` with the `.sha256` file on the release page.

## Screenshots

![The Studio with a skin in the Glow on Night theme](docs/screenshots/studio-glow-on-night.png)

| Library | Inspector |
| --- | --- |
| ![The Library with the Ink on Paper theme and knob choices](docs/screenshots/studio-library.png) | ![The Inspector with a radio button selected](docs/screenshots/studio-inspector.png) |

![The built-in Quick-Start Tutorial](docs/screenshots/help-tutorial.png)

## Screens

| Screen | What it does |
| --- | --- |
| **Setup** | Checks everything the app needs: python3, Zig, the MPC plugin builder SDK, the MPC SDK, and the agent (the Claude command-line tool or an Anthropic API key stored in your Keychain). |
| **Agent** | An AI assistant that creates and builds the plugin, following the `mpc-plugin-dev` skill and both SDKs. It works only inside your projects folder and is never allowed to install anything on your MPC. |
| **Studio** | The design editor for the touch skin (`TUI.json`), desktop layouts and `ui.json` projects. Arrange knobs, faders, buttons, radio groups, panels and labels; bind them to parameters; assign Q-Links; swap, scale and restyle components; try them out in Play mode. |
| **Build** | Builds the plugin, runs the SDK's tests and the host-simulator preview, validates the result and installs it on your MPC when you press Install. |
| **MIDI** | Maps a MIDI controller to MPC functions and generates a Lua controller script. |

### Studio highlights

- **Component library generated in code.** Knobs, faders, buttons, radio groups, combobox sliders, panels and labels in two themes: *Ink on Paper* (dark on light) and *Glow on Night* (light on dark).
- **Styles.** Apply a complete style to one page or to every page. Every parameter binding is kept. Sixteen ready-made styles are in [Plugin Studio Styles](https://github.com/Daxmatic/PluginStudio-Styles).
- **My Components.** Save any selection and insert it into another skin, rebound to another parameter.
- **Swap and restyle.** Swap one widget, every widget of the same kind on a page, or a shared definition everywhere it is used, in one undo step.
- **Stage readability.** Checks text size (30 px by default) and contrast (7:1 by default) for use on stage, and fixes the whole skin in one step.
- **Play mode.** Operate the controls on the canvas, including knob and menu overlays.
- **New in 1.1: displays and envelopes.** An ADSR envelope (draggable curve, one parameter per stage), an LCD readout, a paged grid of tiles with back and next buttons, and switchable page backgrounds. The envelope has been tested on an MPC Live III; the readout, grid and backgrounds have not been tried on a real MPC yet.
- **New in 1.1: hide a layer.** The eye in the Layers panel hides a widget or component on the canvas while you work. The skin file is not changed.
- **New in 1.1: film-strip check.** Checks warn when a knob's frame count does not divide its strip picture.
- **New in 1.2: theme editor and colour panel.** Edit a theme's colours and outline width, with one colour panel for every colour field. Redraw selected widgets in another theme.
- **New in 1.2: My Components by kind.** Grouped, searchable, with a compact list view, and five more on/off buttons in the Library.
- **New in 1.2: Presets tab.** Write the plugin's factory presets, check them against the MPC's rules and the plugin, and import presets saved on the MPC. Not yet tried on a real MPC.
- **New in 1.2: Q-Link focus areas on the canvas.** Drag, resize and nudge up to four areas, components fit them on their own, Rebuild rectangles makes equal frames (on every page at once if you like), and several areas move and resize together.
- **New in 1.2: selecting and arranging.** Drag a rubber band over empty canvas to select, align and distribute whole components, and Match size gives shared components the size most of them have. Cards are laid out again by the SDK's rules when they change size, and Checks flags parts outside their card.
- **New in 1.3: Flat themes and styles.** Six flat themes with a new Flat knob, also available as styles in Library → Styles (This page / All pages), made by the app itself. Not yet tried on a real MPC.
- **New in 1.3: header bar, tab bar and section panels.** The plugin's name above the Q-Link slots, a tab bar for A/B page pairs, and titled panels behind groups of controls. Not yet tried on a real MPC.
- **New in 1.3: Browse All Components.** My Components opens short, with Kind and Style chips, and a large window with big pictures to choose from.
- **New in 1.3: Colour by group, Move to page, Organise by group and Match Twins' Layout** for arranging controls across pages, plus Button and Radio Banks, install on a chosen drive, and a source tree grouped by feature (see ARCHITECTURE.md).
- **Safe file handling.** Skin files are read and written with key order and duplicate keys preserved, so the MPC reads them exactly as before.

## More styles

The app comes with two built-in themes and, since 1.3, six **Flat** themes that are also styles (Library → Styles), made by the app itself with no download. Many more looks are in the companion repository **[Plugin Studio Styles](https://github.com/Daxmatic/PluginStudio-Styles)**:

- **Sixteen more complete styles:** Rainbow Dark, Rainbow Light, Neon Tube, Analog Amber, Candy Pop, Phosphor CRT, Synthwave Sunset, Blueprint, Aurora Glass, 70s Sunburst, Circuit Board, Liquid Gloss, Walnut Mono Synth, Tweed Amp, Stompbox Enamel and Drum Machine Grey.
- **What each style includes:** knobs (unipolar, bipolar, menu), faders, toggles, 2-, 3- and 4-way segment switches, cards and a page background, all with text of at least 30 px.
- **Install them:** in **Library → Styles**, click **Download Styles** (or **Install from File…** with a downloaded pack zip). No Terminal needed. The styles then appear there and in **My Components**; apply one to a page or to the whole plugin.
- **A reference plugin** (AllUIStuff) that shows every style on the MPC.
- **Licence:** the artwork is CC BY 4.0, so you can use it in your own plugins, also commercially, with credit.

New styles are added over time.

## Requirements

- **A Mac with Apple silicon** (M1 or later) running **macOS 27.2** or later. Intel Macs are not supported: they cannot run macOS 27.
- **Xcode 27** to build from source.
- **MPC plugin builder SDK and MPC SDK.** These are separate products under their own licences and are not part of this repository. Point to their folders in Setup.
- **Python 3**, with Pillow for the host-simulator preview. Setup offers to install it.
- **Zig**, used by the SDK for ARM builds of standalone MPC plugins.
- **For the agent (optional):** the [Claude Code](https://claude.com/claude-code) command-line tool, or an Anthropic API key.
- **For installing on an MPC from the app (optional):** the MPC's developer mode (see below).

### Your MPC

Plugins made with Plugin Studio run on a standalone MPC only when it is set up for third-party plugins:

1. **MPC OS 3.10.1 or later.** Earlier versions cannot load third-party plugins; update the MPC first.
2. **External plugins switched on:** Preferences → Enhancements (Beta) → turn on **Enable Enhancements** and **External Plugin Support**. This switch only exists on MPC OS 3.10.1 and later. Third-party plugins can crash the MPC, so save often.
3. **To install from the app over the network:** turn on **developer mode** (Preferences → Info: tap the version value 3 times, the serial number value 2 times, then the firmware version once). This starts the MPC's SSH server. Keep the MPC and the Mac on the same network, and switch developer mode off again on networks you don't control.

Without developer mode you can still copy the built plugin folder to `VST2 Plugins` on a USB drive or SD card.

The plugins run on MPC X, X SE, Live, Live II, One, One+, Key 61, Key 37, Force, MPC Live III, MPC XL and later. An **MPC Sample** (firmware 1.4.0 or later) runs effects only, as Knob FX: in *MIDI Config* turn on *Dev Enhancements (Beta)* and *Custom Plug-In Support*, then copy plugins to `VST2 Plugins` on its microSD card in *SD Card Access* mode. These details come from the MPC plugin builder SDK; its documentation is the reference.

**Tested on:** MPC Live III with MPC OS 3.10 and 3.11. Other models should work as the SDK describes, but have not been tried with Plugin Studio yet; reports are welcome.

## Build from source

1. Clone the repository and open `MPC UI Studio.xcodeproj` in Xcode.
2. In **Signing & Capabilities**, select your own team. Forks should also change the bundle identifier (`com.dax.PluginStudio`).
3. Build and run the **MPC UI Studio** scheme. The app is called **Plugin Studio**.
4. Run the tests with ⌘U. Most use Swift Testing. A few use reference skins on the author's Mac and are skipped elsewhere.

The app is not sandboxed, because it runs python3, Zig and the agent CLI. It is meant to be distributed outside the Mac App Store, signed with a Developer ID and notarized.

## Tips

### Give the agent one AGENTS.md that combines both SDKs

The MPC plugin builder SDK and the MPC SDK each have their own `AGENTS.md`. An agent that reads only one of them misses half the picture. Put a small `AGENTS.md` of your own in a folder next to both SDKs, and import it in **Setup → AGENTS.md instructions**. Keep it short:

1. **Route the task.** Plugins (instruments and effects) go to the plugin builder SDK; everything else (file formats, controller scripts, expansions, protocols) goes to the MPC SDK. If it's unclear, the agent asks.
2. **Follow that SDK's own `AGENTS.md` in full.** Your file only routes the task. It doesn't replace the SDKs' own rules, so don't copy them into it.
3. **Add your own rules on top**, and say why each one exists. An agent follows a rule more reliably, and applies it to cases you didn't list, when it knows the reason.

Keep your own rules in this file, not in the SDKs' files, so they survive SDK updates.

**Example rule: short labels on choice buttons.**

```markdown
## Local UI rules: choice controls

- When a choice control has 2 entries, each label is at most 5 characters.
- When a choice control has more than 2 entries, each label is at most 4 characters.
- Longer names: use a knob with a menu overlay instead.

Why: radio and segment buttons are small on the MPC's touch screen. Longer labels get cut
off or shrink until they can't be read on stage. A knob with a menu overlay shows the full
name and is easier to hit.
```

Other rules worth adding: never install on the MPC without being asked, validate every generated file with the SDK's validator, and say plainly when something hasn't been tested on a real MPC.

## Known issues

- **Pop-up and pull-down menus sometimes close by themselves** right after opening, on macOS 27.2. It happens about one time in five, with any mouse or trackpad, and also in other apps. It looks like a macOS problem rather than one in this app. If it happens, click the menu again.

## Report a bug

This is a beta, so bugs are likely. Please open an issue at **[github.com/Daxmatic/PluginStudio/issues](https://github.com/Daxmatic/PluginStudio/issues)** and include:

1. What you did, what you expected, and what happened instead.
2. Your macOS version and Mac model, and the Plugin Studio version (**Plugin Studio → About Plugin Studio**).
3. Your MPC model and MPC OS version, if the MPC is involved.
4. A screenshot, and the log from the Build or Agent screen if there is one. Remove anything private first, such as API keys or IP addresses.

Ideas and feature requests are welcome there too.

## Safety

Nothing is installed on your MPC unless you press **Install** in Build and confirm. The agent's install tools are blocked. The Anthropic API key is stored only in your macOS Keychain.

## How this app was made

I built Plugin Studio with the help of AI: Claude, OpenAI's Codex, local models through oMLX, and other coding agents and large language models. They helped me write the code, track down bugs and test the app. That's no secret. I designed the app, decided what it does, and checked and tried every change on my own MPC. The goal is a great tool for the MPC community.

## Licence

Copyright 2026 Daxmatic. Licensed under the [Apache License 2.0](LICENSE).

"Akai", "Akai Professional" and "MPC" are trademarks of inMusic Brands, Inc., used here only to describe compatibility.
