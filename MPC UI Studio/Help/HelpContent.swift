//
//  HelpContent.swift
//  MPC UI Studio
//
//  The help pages and the quick-start tutorial, kept as plain data so the
//  help window, the menu and any future export all read from one source.
//

import Foundation

enum HelpBlock {
    case heading(String)
    case text(String)
    case steps([String])
    case bullets([String])
    case tip(String)
    case warning(String)
}

struct HelpTopic: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let blocks: [HelpBlock]

    static func == (a: HelpTopic, b: HelpTopic) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    static let all: [HelpTopic] = [overview, tutorial, setup, mpc, agent, studio, library, swapping, play, checks, layout, desktop, build, shortcuts, troubleshooting]

    // MARK: Pages

    static let overview = HelpTopic(id: "overview", title: "Welcome", symbol: "house", blocks: [
        .text("Plugin Studio is for making Akai MPC plugins that look good on the MPC's touch screen. It has five screens, listed in the sidebar:"),
        .bullets([
            "Setup: checks the tools the app needs (Python, Zig, the agent) and the two SDKs.",
            "Agent: an AI assistant that builds the plugin itself, following the mpc-plugin-dev skill and both SDKs.",
            "Studio: the design editor. You arrange knobs, sliders, buttons and labels on the MPC's screen, restyle them, and try them out in Play mode.",
            "Build: builds, tests and validates the plugin, and installs it to your MPC when you press Install.",
            "MIDI: maps a MIDI controller to MPC functions and generates a Lua controller script."
        ]),
        .tip("New here? Start with the Quick-Start Tutorial in the sidebar of this window."),
        .text("Nothing is ever installed on your MPC without you pressing the Install button yourself. The agent is not allowed to install.")
    ])

    static let tutorial = HelpTopic(id: "tutorial", title: "Quick-Start Tutorial", symbol: "graduationcap", blocks: [
        .text("This walks you from nothing to a plugin with a styled screen you have tried out. It takes about fifteen minutes."),
        .heading("1. Check your setup"),
        .steps([
            "Open Setup (⌘1). Every line should show a green tick: python3, Zig, the two SDK folders and, for the agent, either the Claude command-line tool or an Anthropic API key.",
            "If something is red, use Choose… to point to the right file or folder, then Check. The sidebar footer says \"Toolchain ready\" when all is well.",
            "Prepare your MPC too: MPC OS 3.10.1 or later with External Plugin Support turned on. The Your MPC page in this help lists every setting."
        ]),
        .heading("2. Create a plugin"),
        .steps([
            "Open Agent (⌘2) and choose New Plugin… (⌘N).",
            "Fill in the manufacturer, the plugin name, whether it supports MPE, and whether it should also run in the MPC desktop software. Press Start Building.",
            "Watch the agent work. It creates the project, builds it and runs the SDK's tests. When it finishes it tells you where the project is."
        ]),
        .heading("3. Open it in the Studio"),
        .steps([
            "In the Agent toolbar choose Open in Studio and pick your project (or use File > Open Project…, ⌘O).",
            "The Studio opens the plugin's skin. If the project has a ui.json, switch between Layout (the SDK's grid) and Skin (free-form) at the top."
        ]),
        .heading("4. Design the screen"),
        .steps([
            "Switch the right-hand panel to Library (⌥⌘2). Pick a theme and drag a knob onto the canvas. It binds to the next free parameter automatically.",
            "Click a widget on the canvas to select it. Drag to move, drag the corner handles to resize, use the arrow keys to nudge (Shift = 10 px).",
            "Open the Inspector (⌥⌘1) to change colours, text, size and the parameter a widget controls.",
            "Not happy with a knob? Select it, use Swap component… in the Inspector, and choose another from the Library. It keeps the parameter and the size. \"Swap everywhere\" restyles every use of a shared knob at once."
        ]),
        .heading("5. Try it"),
        .steps([
            "Turn on Play in the toolbar (⌥⌘P). Drag knobs up and down, drag sliders, click buttons and radio segments.",
            "Labels show the live value, with its unit or choice name.",
            "Double-click a knob that has an overlay to see the mock knob or menu overlay. Click outside it to close.",
            "Reset values returns everything to defaults. Turn Play off to edit again."
        ]),
        .heading("6. Check readability for the stage"),
        .steps([
            "Open Checks (⌥⌘3). The Readable on stage box shows your minimum text size and contrast (30 px and 7:1 by default).",
            "Press Fix stage readability to enlarge and recolour text that falls short. It is one undo step."
        ]),
        .heading("7. Save, build, install"),
        .steps([
            "Save with ⌘S.",
            "Open Build (⌘4) and run the steps in order: build, test with the host simulator, validate.",
            "When you are happy, choose Install… next to your MPC and confirm. This is the only place anything is installed."
        ]),
        .tip("Stuck at any point? The Troubleshooting page lists the common problems.")
    ])

    static let setup = HelpTopic(id: "setup", title: "Setup", symbol: "gearshape.2", blocks: [
        .text("Setup lists everything the app depends on and whether it was found."),
        .bullets([
            "python3 (with Pillow, which the preview renderer needs; Setup offers an install button).",
            "Zig, used to build for the MPC's arm64 and arm32 processors.",
            "The Plugin Builder SDK and the MPC SDK folders.",
            "The agent: either the Claude command-line tool, or the Anthropic API with a key stored in your Keychain."
        ]),
        .text("Use Choose… to select a different file or folder and Check to test it again."),
        .tip("The agent can search the web and fetch web pages when the Claude command-line engine is selected. Avoid putting private information in your prompts.")
    ])

    static let mpc = HelpTopic(id: "mpc", title: "Your MPC", symbol: "pianokeys", blocks: [
        .text("A standalone MPC runs your plugins only when it is set up for third-party plugins. Do this once on the MPC itself."),
        .heading("1. Update to MPC OS 3.10.1 or later"),
        .text("Earlier versions cannot load third-party plugins. Check the version under Preferences → Info and update the MPC first if it is older."),
        .heading("2. Turn on external plugins"),
        .steps([
            "Open Preferences → Enhancements (Beta).",
            "Turn on Enable Enhancements.",
            "Turn on External Plugin Support."
        ]),
        .warning("Third-party plugins can crash the MPC. Save your projects often while you try a new plugin."),
        .heading("3. Install from this app: developer mode"),
        .text("Install on the Build screen sends the plugin over the network. For that, the MPC's developer mode must be on; it starts the MPC's SSH server."),
        .steps([
            "Open Preferences → Info.",
            "Tap the version value 3 times, the serial number value 2 times, then the firmware version once.",
            "Keep the MPC and the Mac on the same network. Find MPCs on the Build screen should now list it."
        ]),
        .tip("Switch developer mode off again when you are on a network you don't control, such as a venue or a hotel."),
        .heading("Without developer mode"),
        .text("Copy the built plugin folder (Show output folder on the Build screen) to the VST2 Plugins folder on a USB drive or SD card, and plug it into the MPC."),
        .heading("Which MPCs"),
        .bullets([
            "MPC X, X SE, Live, Live II, One, One+, Key 61, Key 37, Force, MPC Live III, MPC XL and later.",
            "MPC Sample (firmware 1.4.0 or later) runs effects only, as Knob FX. In MIDI Config turn on Dev Enhancements (Beta) and Custom Plug-In Support, then copy plugins to VST2 Plugins on its microSD card in SD Card Access mode.",
            "Tested with Plugin Studio on an MPC Live III with MPC OS 3.10 and 3.11. The other models come from the MPC plugin builder SDK, whose documentation is the reference."
        ])
    ])

    static let agent = HelpTopic(id: "agent", title: "Agent", symbol: "sparkles", blocks: [
        .text("The agent builds plugins for you. It must follow the mpc-plugin-dev skill and both SDKs, and it only creates projects inside your projects folder."),
        .heading("Starting"),
        .bullets([
            "New Plugin… asks for the manufacturer, plugin name, MPE support and desktop support, then starts the build.",
            "You can also ask questions about an existing project in the message box at the bottom.",
            "Stop interrupts a running turn. Clear empties the conversation."
        ]),
        .heading("What it will not do"),
        .bullets([
            "Install, update or remove a plugin. Only the Install button in Build does that.",
            "Edit the SDK folders.",
            "Use more than three characters on a radio-button label. It uses a knob with a menu overlay instead."
        ])
    ])

    static let studio = HelpTopic(id: "studio", title: "Studio basics", symbol: "paintbrush.pointed", blocks: [
        .text("The Studio shows pages and layers on the left, the canvas in the middle, and the Inspector, Library or Checks on the right."),
        .heading("Working on the canvas"),
        .bullets([
            "Click selects. Shift- or ⌘-click adds to the selection.",
            "Drag moves. The handles on a selected widget resize it.",
            "Arrow keys nudge by 1 px, Shift+arrow by 10 px.",
            "⌘D duplicates, Delete removes, ⌘A selects everything on the page, Esc clears the selection.",
            "Undo and Redo (⌘Z, ⇧⌘Z) work on every edit. One drag or one fix is one step."
        ]),
        .heading("Touch skin and desktop layouts"),
        .text("The touch skin (TUI.json) is the 1280 × 628 screen with the Q-Link sidebar on the right. Desktop layouts have their own sizes. See Desktop layouts."),
        .heading("View controls"),
        .bullets([
            "Zoom with ⌘+ and ⌘−. ⌘0 fits the whole page in the window.",
            "Q-Link groups and Sidebar zone toggles show the hardware areas on the touch screen."
        ]),
        .warning("Widgets with proportional or relative positions can't be moved on the canvas, so the app does not change how the MPC lays them out.")
    ])

    static let library = HelpTopic(id: "library", title: "Library and My Components", symbol: "square.grid.2x2", blocks: [
        .text("The Library is a set of widgets generated in code: knobs, faders, buttons, radio groups, panels and labels, in two themes: Ink on Paper (dark on light) and Glow on Night. Pick a theme, adjust the options, then drag a widget onto the canvas."),
        .bullets([
            "Knob + Knob Overlay and Knob + Menu Overlay open a full-screen overlay on double-click. Use the menu version for parameters with more than a few choices.",
            "Radio buttons show at most three characters per label. Longer names stay on the data wheel.",
            "Bound widgets pick the next free parameter, or the one you choose."
        ]),
        .heading("My Components"),
        .text("Select one or more widgets and use Save selection in the My Components section of the Library. Saved components appear there and can be inserted into any skin, rebound to another parameter. Widgets that sit inside a shared component can be saved too."),
        .tip("The library will grow over time. Your saved components are stored on this Mac and are not part of any one project.")
    ])

    static let swapping = HelpTopic(id: "swapping", title: "Swap, scale and restyle", symbol: "arrow.triangle.swap", blocks: [
        .heading("Swap"),
        .text("Select a widget and use Swap component… in the Inspector. Choose a Studio library item or one of your saved components. The new widget keeps the old parameter and its centre. Turn on Fit to the old size to keep the same width and height."),
        .heading("Swap many at once"),
        .text("Select one component and choose Select all like this in the Inspector (or right-click it in Layers, or ⌥⌘A). Every component of the same kind on the page is selected. You can also ⌘-click or ⇧-click rows in Layers. Then use Swap … components in the Inspector: each one keeps its parameters and position, is fitted to its old area and its slot, and the whole swap is one undo step. Tick Every component like this on all pages in the swap window to do it across the whole skin at once."),
        .heading("Swap everywhere"),
        .text("When a widget belongs to a shared component, the Inspector shows how many places use it. Swap everywhere… replaces the widget inside the shared definition, so all of those places change together. Use it to restyle a whole plugin: select one knob, swap it, and every knob that shares it follows."),
        .heading("Scale"),
        .bullets([
            "Scale with artwork… resizes a widget and re-draws its artwork to match, so it stays sharp.",
            "Fit to row fills the space available in its Q-Link row. The result is kept inside the row.",
            "With several widgets selected, Scale group with artwork… grows or shrinks them together and keeps their layout and bindings.",
            "Enlarging is capped at 2×."
        ]),
        .warning("Saved components with more than one parameter, or with their own shared definitions, can't be swapped inside a shared component yet.")
    ])

    static let play = HelpTopic(id: "play", title: "Play mode", symbol: "play.circle", blocks: [
        .text("Play mode lets you operate the design on the canvas, to see how knobs, sliders and buttons behave. Turn it on with Play in the toolbar or ⌥⌘P."),
        .bullets([
            "Knobs: drag up or down. Hold Shift for fine control.",
            "Sliders: the thumb follows the mouse.",
            "Buttons: radio segments select, toggles flip.",
            "Widgets bound to the same parameter move together.",
            "Name and Value labels show the parameter name and its live value with the unit or choice name.",
            "Double-click a control that opens an overlay to see a mock knob or menu overlay. Click outside to close it."
        ]),
        .text("Reset values (toolbar or Studio menu) puts every control back to its default."),
        .warning("Play mode is a mock. There is no sound, and the drag speed is not the MPC's real drag feel. Use the host simulator preview in Build to see real rendering.")
    ])

    static let checks = HelpTopic(id: "checks", title: "Checks and stage readability", symbol: "checkmark.seal", blocks: [
        .text("The Checks panel lists problems in the current page: controls that are too small to touch, text that is too small or has too little contrast, widgets that extend past the page, widgets under the Q-Link sidebar, radio captions that are too long, labels sitting over radio buttons, and images that are missing."),
        .heading("Readable on stage"),
        .bullets([
            "Set the smallest text size (22–48 px) and the contrast you want on the touch screen. The defaults are 30 px and 7:1.",
            "Fix stage readability enlarges text boxes and recolours text that falls short. One undo reverts it.",
            "Fix all pages to SDK values (Checks panel, or Edit menu) fixes every page at once: text size and contrast, touch targets of at least 48 px, widgets outside the tab, and radio captions over three characters. It also reaches inside shared components: the segments of a switch are spread evenly across the slot at the SDK's size (56 px tall, 8 px apart), and pictures that don't match their widget are redrawn at its size, with corners and icons kept sharp (saved as new files; the next build moves the unused originals to the Trash). One undo reverts it all. Problems that need your decision, such as a parameter that does not exist or a missing image, are only reported.",
            "Desktop layouts keep the standard 16 px on-screen rule."
        ])
    ])

    static let layout = HelpTopic(id: "layout", title: "Layout editor (ui.json)", symbol: "rectangle.grid.3x2", blocks: [
        .text("When a project has a ui.json, the Layout editor shows the SDK's grid of pages and slots. It is the quickest way to arrange controls."),
        .bullets([
            "Add, move and remove pages. Right-click a page for more.",
            "Select a slot to choose its parameter, widget, overlay and polarity.",
            "Choice parameters with long names are flagged. Convert to knob with menu fixes them in one click.",
            "Save ui.json writes the file. Other keys in it are left as they were."
        ])
    ])

    static let desktop = HelpTopic(id: "desktop", title: "Desktop layouts", symbol: "macwindow", blocks: [
        .text("Plugins that also run in the MPC desktop software have GUI.json, GUI-Popout.json and GUI-ProgramEdit.json. Use the file picker in the Studio toolbar to switch between the touch skin and these layouts."),
        .bullets([
            "New desktop layout creates an empty one with the right size. It never overwrites an existing file.",
            "Desktop pages have their own design size and scale. The status bar shows both.",
            "Shared overlays imported from other files are shown but are read-only."
        ])
    ])

    static let build = HelpTopic(id: "build", title: "Build and install", symbol: "hammer", blocks: [
        .text("Build runs the SDK's steps for the selected project: build, test in the host simulator, and validate. Run them in order. Each step shows its log, and you can open the output folder."),
        .bullets([
            "Before it compiles, Build tidies the project: pictures in skins/ that no skin file uses any more (an earlier style, pictures replaced by Fix all, deleted widgets) and old skins.off folders go to the Trash, so only what the plugin shows is installed. browser_images/ is never touched, and pictures still in your undo history are kept. The Build log lists what was moved.",
            "Turn on Also build for the MPC desktop software to include the desktop build.",
            "Find MPCs looks for your MPC on the network.",
            "Install… asks you to confirm before anything is sent to the MPC.",
            "SSH deploy: enter the login (for example root@192.168.1.20) and the folder on the MPC, then press Deploy…. It copies the built plugin folder there with tar over ssh. It uses your SSH key (no password prompt), so set it up once with ssh-copy-id. The MPC needs tar."
        ]),
        .heading("One project folder"),
        .text("Open the plugin project folder once. Studio, Build and deploy all use that same folder. If you pick the build output folder by mistake, the project it was built from is opened instead."),
        .bullets([
            "Until you customize it, the UI is generated from ui.json. Studio shows it read-only; edit ui.json in Layout.",
            "Customize as skin… copies the generated UI into the project's skins/ folder so you can design every widget. Builds then use skins/ and ignore ui.json.",
            "Use ui.json again… puts skins/ away (renamed, never deleted) so builds generate from ui.json again.",
            "The Build button in Studio saves and builds the project, then you can install or deploy from Build."
        ]),
        .warning("Installing replaces the plugin on your MPC. The agent never does this for you.")
    ])

    static let shortcuts = HelpTopic(id: "shortcuts", title: "Keyboard shortcuts", symbol: "keyboard", blocks: [
        .heading("File"),
        .bullets(["⌘N  New Plugin", "⌘O  Open Project", "⌘S  Save", "⇧⌘W  Close Project"]),
        .heading("Edit"),
        .bullets(["⌘Z  Undo", "⇧⌘Z  Redo", "⌘D  Duplicate selection", "Delete  Remove selection", "⌘A  Select everything on the page", "Esc  Deselect"]),
        .heading("Go to"),
        .bullets(["⌘1  Setup", "⌘2  Agent", "⌘3  Studio", "⌘4  Build", "⌘5  MIDI"]),
        .heading("Build"),
        .bullets(["⌘B  Build everything (compile, parameters, tests, previews, validate)", "⌥⌘B  Compile only", "⌘R  Render previews", "⌘U  Run tests", "⇧⌘V  Validate", "⌘.  Stop", "Installing on the MPC has no shortcut: press the button on the Build screen."]),
        .heading("Studio"),
        .bullets(["⌘+  Zoom in", "⌘−  Zoom out", "⌘0  Fit to window", "⌥⌘P  Play mode", "⌥⌘1  Inspector", "⌥⌘2  Library", "⌥⌘3  Checks", "⌥⌘4  Q-Links", "⌥⌘5  Params", "⌥⌘A  Select all components like the selection", "⌘L  Fit component to its slot", "⇧⌘L  Fit every component on the page", "⌘]  Bring forward", "⌘[  Send backward", "⌥⌘←  ⌥⌘→  Previous / next page", "Arrow keys  Nudge 1 px (Shift: 10 px)"]),
        .heading("Help"),
        .bullets(["⌘?  This help"])
    ])

    static let troubleshooting = HelpTopic(id: "troubleshooting", title: "Troubleshooting", symbol: "wrench.and.screwdriver", blocks: [
        .bullets([
            "Agent says it is not ready: open Setup and fix the red items. The Claude tool must be found, or an API key saved.",
            "The preview renderer fails: Pillow is probably missing. Setup has an install button.",
            "A widget can't be moved or scaled: it uses proportional or relative bounds, or lives in a shared or imported definition.",
            "An image shows a red dashed box: the file it names is missing from the skin folder.",
            "Swap says a component can't be used: it has several parameters or its own definitions. Insert it normally instead.",
            "Nothing happens when you double-click in Play mode: the control has no overlay, or it is not bound to a parameter.",
            "Saved changes don't show on the MPC: build and install again from Build.",
            "The plugin doesn't appear on the MPC: check MPC OS 3.10.1 or later and External Plugin Support (see Your MPC).",
            "Find MPCs finds nothing: turn on developer mode, and put the MPC and the Mac on the same network (see Your MPC)."
        ]),
        .text("Files are backed up when saved, so an earlier version of a skin file can be recovered from its backup next to it.")
    ])
}
