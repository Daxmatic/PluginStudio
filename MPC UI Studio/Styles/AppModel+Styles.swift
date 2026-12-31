//
//  AppModel+Styles.swift
//  MPC UI Studio
//
//  Apply a style to the page on screen, or to every page.
//

import Foundation

extension AppModel {

    enum StyleScope { case page, allPages }

    /// A project whose UI is still generated from ui.json has only a read-only preview. Copy it into
    /// skins/ first (the same step as "Customize as skin"), then apply on the page that was on screen.
    func customizeAndApplyStyle(_ style: LibraryStyle, scope: StyleScope) {
        let page = skin?.currentTabIndex ?? 0
        customizeGeneratedUI()
        guard let skin, skin.isEditable else { return }
        if skin.tabs.indices.contains(page) { skin.currentTabIndex = page }
        applyStyle(style, scope: scope)
    }

    /// Every style gets its own Combobox widget in My Components ("<Style> - Combobox"), drawn from the style's colours.
    /// The other widgets come from the style export; this one is generated, so it is made here when missing.
    func ensureStyleComboboxes() {
        // Style comboboxes saved before the handle fix carry "Invalid", and before V3 their own menu overlay
        // (empty on the MPC): make them again once.
        let key = "styleComboboxesV3"
        if !UserDefaults.standard.bool(forKey: key) {
            for old in components.components where old.name.hasSuffix(" - \(StyleKind.combobox.label)") { components.delete(old) }
            UserDefaults.standard.set(true, forKey: key)
        }
        for style in styles.styles { ensureStyleCombobox(style) }
    }

    /// The Flat themes as styles (FlatStyles): made at the first launch, and again when the app draws them
    /// differently, off the main actor.
    func prepareFlatStyles() async {
        if await FlatStyles.ensure(Theme.flat, styles: styles.root, components: components.root) {
            styles.reload()
            components.reload()
        }
        for style in styles.styles where Theme.flat.contains(where: { $0.id == style.id }) { ensureStyleCombobox(style) }
    }

    func ensureStyleCombobox(_ style: LibraryStyle) {
        let name = "\(style.title) - \(StyleKind.combobox.label)"
        guard !components.components.contains(where: { $0.name == name }),
              let item = ComponentLibrary.items.first(where: { $0.id == "combobox-slider" }) else { return }
        var options = LibraryOptions()
        options.parameter = 1
        // A Flat style is a built-in theme: its own colours, not ones read back from style.json.
        let theme = Theme.flat.first { $0.id == style.id } ?? Theme.from(style)
        guard let made = item.make(theme, options) else { return }
        let temp = FileManager.default.temporaryDirectory.appending(path: "mpcstudio-style-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        let doc = SkinDocument.blank(in: temp)
        do {
            try AssetWriter.write(made.assets, into: doc.folder)
            doc.addComponent(made)
            doc.selection = Set((doc.currentTab?.nodes ?? []).filter { $0.depth == 0 }.map(\.id))
            _ = try components.save(name: name, from: doc, nodes: doc.selectedNodes)
        } catch {
            // Applying the style reports the widget as missing.
        }
    }

    @discardableResult
    func applyStyle(_ style: LibraryStyle, scope: StyleScope) -> Task<Void, Never>? {
        guard let skin else { return nil }
        ensureStyleCombobox(style)
        let tabs = scope == .page ? [skin.currentTabIndex] : Array(skin.tabs.indices)
        return Task {
            // The SDK's untouched MPE pictures, so the MPE page can be re-tinted after an earlier style.
            let originals = await MPEArtwork.ensureOriginals(toolchain)
            guard self.skin === skin else { return }
            applyStyle(style, toTabs: tabs, in: skin, mpeOriginals: originals)
        }
    }

    private func applyStyle(_ style: LibraryStyle, toTabs tabs: [Int], in skin: SkinDocument, mpeOriginals: URL?) {
        do {
            let report = try StyleApplier.apply(style, toTabs: tabs, in: skin, components: components, library: styles,
                                                mpeOriginals: mpeOriginals)
            images.invalidate()
            statusMessage = "\(style.title): \(report.summary)"
            if let project = projectURL, tabs.count == skin.tabs.count {
                // The Sounds mode tile and Track Edit icon follow the style (only ones Plugin Studio drew itself).
                Task {
                    let lines = await BrowserImages.make(project: project, style: style, tc: toolchain, remake: true)
                    if let first = lines.first { statusMessage = (statusMessage ?? "") + " · " + first.replacingOccurrences(of: "Plugin Studio: ", with: "") }
                }
            }
            if !report.missing.isEmpty {
                lastError = "Some \(style.title) widgets are not in My Components (\(report.missing.joined(separator: ", "))). Install the style pack again with Download Styles in Library > Styles."
            }
        } catch {
            lastError = error.localizedDescription
        }
    }
}
