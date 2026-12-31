# Changelog

## Next

- **Colour by group** (Q-Links panel): every card gets an outline in the colour of the focus area it sits in (red, orange, yellow, green), so the rows or columns of a controller are easy to tell apart on the MPC's screen. The outlines follow the cards when they are moved or fitted, on every page, and stay inside their area. Tried on an MPC Live III with the always-visible Focus widget.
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
