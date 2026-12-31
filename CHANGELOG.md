# Changelog

## Next

- **Colour by group** (Q-Links panel): every card gets an outline in the colour of the focus area it sits in (red, orange, yellow, green), so the rows or columns of a controller are easy to tell apart on the MPC's screen. The outlines follow the cards when they are moved or fitted, on every page, and stay inside their area. Tried on an MPC Live III with the always-visible Focus widget. Controls sharing one slot, such as a bank's four buttons, get one outline around them all.
- **Move to page…** (Inspector): move the selected components to another page or sub-page. They go to the first free slots of that page (in reading order, blocks of several slots stay together), to a slot you choose, or stay where they are. Their Q-Link knobs move with them: freed on the old page, set beside the new slot on the new one, and a page without Q-Link areas gets the old page's. One undo step.
- **The plugin the agent just built opens in the Studio by itself.** When an agent run changes a plugin, the Studio loads it (or reloads it, on the same page) without leaving the Agent screen. Unsaved Studio edits are never replaced.
- **Button Bank · 2×2** (Library → Buttons & Radio): four on/off buttons in one Q-Link slot, each with its own parameter and that parameter's name on it, so switches such as Sync, FM or MPE On share a card. A new bank takes the page's free on/off parameters first; swapped in for several buttons, it takes their parameters. Names are 30 px, so about eight characters fit. Not yet tried on a real MPC.
- **Radio Bank · 2×2** (Library → Buttons & Radio): a choice of up to four, such as a waveform, as big buttons in one slot, with the full choice names (Sine, Tri, Saw, Pulse). All buttons share the one parameter, tapping one selects that choice, and the data wheel and Q-Link knob step through the same names. A choice of two or three gets two or three buttons. A new one takes a free four-way choice first. Not yet tried on a real MPC.
- **Imported presets get a folder.** In the Presets tab, set the group and folder that presets imported from the MPC go in when their file names have none (sounds saved on the MPC usually don't). The folder is "User" unless you change it.
- **A new preset sets every parameter.** **Add** in the Presets tab makes a preset that already lists all the plugin's parameters at their defaults, ready to tune. **Set all others** fills in the rest of an existing preset, from the preset it starts from where that one sets them.
- **The Agent page is the start page.** New Plugin…, the five plugins you worked on last (one click on a line opens it in the Studio, Open Folder… for anything else) and the chat box, which now says which plugin the agent is working on. File → Open Recent lists the same five. With no plugin open, the Studio shows its own layout dimmed around an empty page, with Open Recent and Open Folder… above it. Closing a project points the agent back at the projects folder.
- **Edit each state of a page.** A page that looks different depending on a parameter, such as the MPE page (MPE On off or on), gets a bar above the canvas to pick the state: **MPE On: Off | On**. The canvas then shows, and lets you select, only what the MPC shows in that state, so the off view and the on view can each be edited. Layers marks the layers that show only in one state ("On only"). With **New items only in this state** ticked, what you add shows only in the state you are viewing. The file keeps its single page with conditions, so nothing changes at build.
- **Choose what to build.** The Build screen lets you build for the standalone MPCs in 32-bit and 64-bit, 64-bit only (MPC Live II, Live III, One+, Key 61, X SE) or 32-bit only, and the desktop software for macOS and Windows or this Mac only. One kind of MPC takes about half the time of both. The choice is remembered.
- **Organise by group…** (Q-Links panel): sorts the page's components into groups, suggested from the parameter names (Osc 1 Pitch and Osc 1 Wave go in "Osc 1", Filter Cutoff and Filter Reso in "Filter"; names that match nothing go in "Other"). Rename, reorder or regroup them, choose rows or columns, then each group gets its own rows (or columns) and Q-Link area. A group that doesn't fit the rest of the page starts the next sub-page, which is made if needed. Components that overlap stay together, the Q-Links follow, and it is one undo step. With Colour by group on, every group gets its own colour.
- **Twins land in the same slots.** Controls whose names differ by one letter or number (Osc A Pitch and Osc B Pitch, Env 1 and Env 2) are twins. Organise by group puts a twin group in the same slots on the next page (or lined up next to its twin, or like any other group); Move to page has **Twin slots**, which puts each component where its twin is on the other page.
- **Match Twins’ Layout** (Q-Links panel): lays twin sections out the same way, so the same knob edits the same control in each. With A in one Q-Link area and B in another on the same page, every B control goes to the place in B's area that its A twin has in A's area (a B control stray in A's area goes home too). A control whose twin is on another page goes to the slots its twin has there. Names such as "A On", "B Pitch 1" count as twins (B Pitch 1 is the twin of A Pitch 1, not of B Pitch 2). What has no twin and is in the way moves to the first free slots. The Q-Links follow; one undo step.
- **Q-Links place the controls.** Choosing a parameter for a Q-Link moves its control to the slot beside that knob, and what was there trades places with it, in one undo step. Switch it off with the toggle above the Q-Link grid.
- **Move aside.** Moving components to a page moves what is already on those slots to the first free ones (with their Q-Links) instead of leaving it underneath; switch it off in the Move to page popover. On the canvas, dropping a component on another one's slot snaps it in and the other takes its old place (or the first free slot); hold Option while letting go to drop it freely.
- **Layers → All pages.** The Layers panel can list the components of every page, by page, with the Q-Link slot each one sits on. Click one, or several with ⌘-click and Shift-click, on other pages and **Bring to this page** moves them, with their Q-Links, to the free slots of the page on the canvas: make a fresh sub-page and gather controls on it to try a new layout. One undo step. **Show** next to a page opens it on the canvas.
- **Layout** (Q-Links panel → Q-Link areas): ready-made areas for a page: 4 rows, 4 columns, top and bottom halves, left and right halves, or four blocks of 2 × 2. With Fit on, the components move into them.
- **The build agent makes tempo sync like Akai's Delay Sync.** A synced time or rate is one parameter that reads in ms with sync off and as a note value (1/8, 1/4D…) with sync on, and every section gets its own sync switch. Before, it made a separate Division parameter that appeared in another slot when sync was switched on, while the Q-Link kept editing the hidden time.
- **No old files left behind.** Building for one kind of MPC removes the other kind's library from an earlier build (and its line in plugin.json), so a 32-bit MPC never loads a library that no longer matches the skin. Deploying over SSH now replaces the plugin's folder whole, like the Install button: files the new build no longer has are gone. Presets saved on the MPC are in its own Plugin Presets folder and are not touched.
- **Install by address.** Next to Find MPCs, type the MPC's address (or leave it empty to use the SSH login's) and Install uses the SDK installer on it, for an MPC that Find MPCs does not list. The installer replaces the plugin's folder whole and checks that every file arrived. Type a **Drive** (its name, or the number **Drives…** lists) to install somewhere other than the internal storage.
- **Delete a page** (right-click a page in Pages): the page and its Q-Links go, and the pages after it close the gap (a main page's first sub-page becomes the main page). Asks first when the page still has controls on it; one undo step. The last page stays.
- **Flat themes** (Library → Theme → Flat): Navy, Graphite, Ember, Moss, Plum and Paper. Plain panels, a new **Flat** knob (a thick accent arc around a dark cap with a white pointer, no glow), after the SDK's desktop window look. Flat Navy is the new starting theme and Flat the starting knob style.
- **Header Bar, Tab Bar and Section Panel** (Library → Panels & Pages). The header bar puts the plugin's name (and an optional subtitle) in the strip above the Q-Link slots. The tab bar shows which page of a pair you are on (ENGINE A | ENGINE B): put it on both pages, each with its own tab lit, and the function key flips between them with the knobs always on the controls you see. A section panel snaps behind the 2 × 2 slots nearest to where you drop it, with an accent rule and its title in the gap above. The texts are labels you can edit.
- **The Flat themes are styles too.** Library → Styles lists Flat Navy, Graphite, Ember, Moss, Plum and Paper with **This page** and **All pages**, like the downloaded styles: every slot control becomes the flat widget of its kind (knob, bipolar knob, menu knob, fader, switch, combobox, 2/3/4 buttons) on the same parameter and place, on a plain page in the theme colour. Plugin Studio makes them itself at launch, so they need no download; their widgets are in My Components under their own style chip. Not yet tried on a real MPC.
- **My Components opens short.** Choose a **Kind** chip (Knobs, Faders…) and/or a **Style** chip (Aurora, SDK Cyan…), or search, and the matching components show at once under plain headings; each chip shows how many it has. Nothing is open to start with; click a chosen chip again to clear it.
- **Browse All Components…** (My Components): a large window with the kinds and styles down the left and big pictures on the right. Pick Knobs and every knob of every style sits side by side; pick a style and its widgets are together; or search everything. One click puts the component on the page and closes the window.
- Fix five compiler warnings.

## 1.2

### Theme and colour
- **Theme editor.** Edit a theme's colours and outline width. An edited theme gets its own identity, so new artwork never overwrites files already placed in a skin.
- **One colour panel** that slides in beside the Inspector for every colour field, with a square, hue bar, opacity slider and hex entry.
- **SDK kits** are in the theme list alongside the built-in themes.

### Library and components
- **My Components** are grouped by kind (bipolar knobs, vertical and horizontal sliders, buttons with text, radio buttons…), with a compact list view, search, per-style folding, and a way to look inside shared components.
- **Redraw.** Redraw selected widgets in the chosen theme. The Library remembers which item drew which pictures, per skin.
- **Five more on/off buttons:** square LED, round LED, push key, slide switch, flat text.
- **ADSR Envelope with Readouts:** the envelope with each stage's name and value underneath.

### Presets
- New **Presets** tab: write the plugin's factory presets (`presets.json`), check them against the MPC's rules and the plugin, and import presets saved on the MPC.

### Q-Links
- **Focus areas are edited on the canvas** like the old Plugin Studio: yellow areas to drag, resize and nudge, at most four, kept on the page. Position and length can also be typed, with steppers.
- **Components fit the areas by themselves** (one undo step), optionally switched off.
- **Rebuild rectangles** makes equal, full-length frames for every used row or column; **Rebuild on all pages** does it for every page at once.
- **Select several areas** (Shift or ⌘-click), move them together, resize them together through the handles of their outline, or give them the same size.
- Banks options are ordered top-down rows, rows, columns, bottom-up columns; the Groups picker follows the row or column direction.

### Selecting and arranging
- **Rubber-band selection.** Drag over empty canvas to select everything inside.
- **Align and distribute work on whole components.** Parts move as one piece; distribute gives equal gaps.
- **Match size** makes the selected shared components the size most of them have. Plain widgets and multi-part components are skipped and counted in the status line.
- **Cards are laid out by the SDK's rules when they change size** (Match size, fitting to a slot or area), not just scaled: nothing within 4 px of the card's edge, knob cards and fader cards placed like the SDK's own (the knob at its own size, 12 px to its text; the fader 15 px from either side), and anything that can't fit is named in the status line instead of squeezed.
- **New checks:** a part reaching outside its card, and controls for different parameters on top of each other (the SDK preview's own checks). **Lay out cards by the SDK rules** in Checks fixes them in one step.

### Menus
- **Settings… (⌘,)** in the app menu opens the Setup screen.

### Not yet tried on hardware
The ADSR envelope has been tested on an MPC Live III. The Presets tab and the new buttons have not been tried on a real MPC.
