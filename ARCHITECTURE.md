# Where things are

The app's sources (`MPC UI Studio/`) are grouped by feature: everything about one part of the app, its screens and
its logic, sits in one folder. Each file starts with a comment saying what it is for.

| Folder | What it holds |
| --- | --- |
| `App/` | The app's start, the window (`RootView`), the menus (`AppCommands`) and `AppModel`, the state every screen shares |
| `Skin/` | The skin files themselves: reading and writing TUI.json (`MPCJSON`, `SkinModel`, `SkinDocument`), undo, checks (`SkinLinter`), card layout and fitting |
| `Studio/` | The editor screen and its panels (`StudioView`, `StudioPanels`) |
| `Studio/Canvas/` | Drawing the page and playing it like the MPC (`CanvasView`, `CanvasRenderer`, `PlayState`) |
| `Studio/Inspector/` | The right-hand inspector for a component, several components or a page |
| `Studio/Pages/` | Pages and sub-pages: adding, deleting, moving components between them, page states (MPE on/off) |
| `Studio/QLinks/` | Q-Link knobs, their areas and the slot grid, organising by group, matching twins, group colours |
| `Studio/Arrange/` | Aligning, spacing, matching sizes and fitting shared components |
| `Library/` | The component library and My Components; `Library/Generator/` draws the library's artwork and themes |
| `Styles/` | Styles, themes and recolouring, and the colour pickers |
| `Parameters/` | The plugin's parameter table: reading it from the plugin, editing, checking, exporting |
| `Presets/` | The factory presets (`presets.json`) |
| `Build/` | Building with the SDK, the toolchain, installing on an MPC and deploying over SSH |
| `Agent/` | The build agent: the chat screen, the engines (Claude CLI and API), its tools and rules |
| `MIDI/` | Controller scripts for MIDI controllers; `MIDI/Controller/` is their model and the MIDI connection |
| `DesktopLayout/` | The layout for the MPC desktop software's plugin window |
| `Setup/`, `Help/` | The Setup screen and the built-in help |
| `Shared/` | Small things used everywhere: Application Support, running processes, and `Shared/UI/` for small reusable views |

A feature that needs `AppModel` adds to it in its own folder (`AppModel+QLinkAreas.swift` in `Studio/QLinks/`),
and the same for `SkinDocument` (`SkinDocument+Pages.swift` in `Studio/Pages/`), so a feature's code is in one place.

The project uses folders rather than groups: a file added, moved or renamed on disk is in the app without touching
the project file.
